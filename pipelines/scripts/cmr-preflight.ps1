function New-CmrPreflightFinding {
    <#
    .SYNOPSIS
        Creates a CMR readiness finding with the shared assurance shape.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Constructs an in-memory finding object without changing state.')]
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][string]$Id,
        [Parameter(Mandatory)][string]$Category,
        [Parameter(Mandatory)][ValidateSet('Passed', 'Warning', 'Blocked', 'Unassessable', 'Skipped')][string]$Status,
        [Parameter(Mandatory)][string]$Message,
        [Parameter()][AllowEmptyString()][string]$Remediation = ''
    )

    return [pscustomobject]@{
        Id          = $Id
        Category    = "CMR $Category"
        Status      = $Status
        Message     = $Message
        Remediation = $Remediation
        TargetUrl   = ''
    }
}

function Get-CmrPreflightGovernanceSetting {
    <#
    .SYNOPSIS
        Reads one Copilot governance setting from the tenant Power Platform API.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][string]$EnvironmentId,
        [Parameter(Mandatory)][string]$SettingName
    )

    try {
        $encodedName = [uri]::EscapeDataString($SettingName)
        $response = Invoke-CmrApi -EnvironmentId $EnvironmentId -Method GET -Path "/copilotgovernance/environments/$EnvironmentId/settings/${encodedName}?api-version=2024-10-01" -Operation "governance setting '$SettingName'" -PowerPlatformApiHost
    }
    catch {
        return [pscustomobject]@{ Status = 'Unassessable'; Value = $null; Reason = (ConvertTo-CmrSafeMessage -Message ([string]$_.Exception.Message)) }
    }
    if ($response -isnot [System.Collections.IDictionary]) {
        return [pscustomobject]@{ Status = 'Unassessable'; Value = $null; Reason = 'The governance setting response was not a JSON object.' }
    }
    $entry = $response
    if ($response.Contains('results')) {
        $results = @($response['results'] | Where-Object { $_ -is [System.Collections.IDictionary] })
        $settingMatches = @($results | Where-Object { [string]$_['settingName'] -ieq $SettingName })
        if ($settingMatches.Count -eq 0) {
            return [pscustomobject]@{ Status = 'Unassessable'; Value = $null; Reason = "Setting '$SettingName' was not returned by the governance API." }
        }
        if ($settingMatches.Count -gt 1) {
            return [pscustomobject]@{ Status = 'Unassessable'; Value = $null; Reason = "The governance API returned '$SettingName' more than once." }
        }
        $entry = $settingMatches[0]
    }
    $value = if ($entry.Contains('value')) { $entry['value'] } else { $null }
    if ($value -is [bool]) {
        return [pscustomobject]@{ Status = 'Known'; Value = $value; Reason = '' }
    }
    if ($value -is [System.Collections.IDictionary] -and $value.Contains('value') -and $value['value'] -is [bool]) {
        return [pscustomobject]@{ Status = 'Known'; Value = [bool]$value['value']; Reason = '' }
    }
    return [pscustomobject]@{ Status = 'Unassessable'; Value = $null; Reason = "Setting '$SettingName' did not return a Boolean value." }
}

function Get-CmrPreflightRoleDefinition {
    <#
    .SYNOPSIS
        Returns the CMR platform role names accepted for an app or repository scope.
    .DESCRIPTION
        CMR does not publish a role-definition route on the environment or tenant
        Power Platform API. The preview CLI uses a fixed set of platform app and
        repository role names, so preflight validates configured roles against that
        set without pretending a missing preview endpoint returned an assessment.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'EnvironmentId', Justification = 'Retained to match caller environment context; known platform roles are scope-specific and require no API lookup.')]
    param(
        [Parameter(Mandatory)][string]$EnvironmentId,
        [Parameter(Mandatory)][ValidateSet('app', 'repository')][string]$Scope
    )

    $names = if ($Scope -eq 'app') {
        @('MicrosoftAppReader', 'MicrosoftAppContributor', 'MicrosoftAppTestOperator')
    }
    else {
        @('RepositoryContributor', 'RepositoryOwner')
    }
    return [pscustomobject]@{ Status = 'Known'; Names = @($names); Reason = '' }
}

function Get-CmrPreflightTargetConnection {
    <#
    .SYNOPSIS
        Reads target shared-connection readiness from the tenant Power Platform API.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][string]$EnvironmentId,
        [Parameter(Mandatory)][string]$ConnectionId
    )

    try {
        $encodedEnvironmentId = [uri]::EscapeDataString($EnvironmentId)
        $response = Invoke-CmrApi -EnvironmentId $EnvironmentId -Method GET -Path "/connectivity/environments/$encodedEnvironmentId/connections?api-version=2024-10-01" -Operation 'connection list readiness' -PowerPlatformApiHost
    }
    catch {
        return [pscustomobject]@{ Status = 'Unassessable'; Connection = $null; Reason = (ConvertTo-CmrSafeMessage -Message ([string]$_.Exception.Message)) }
    }
    if ($response -isnot [System.Collections.IDictionary] -or -not $response.Contains('value')) {
        return [pscustomobject]@{ Status = 'Unassessable'; Connection = $null; Reason = 'The connection list response did not contain a connection array.' }
    }
    $normalizedConnectionId = $ConnectionId.Trim()
    $matchingConnections = [System.Collections.Generic.List[object]]::new()
    foreach ($item in @($response['value'])) {
        if ($item -isnot [System.Collections.IDictionary]) { continue }
        $candidates = [System.Collections.Generic.List[string]]::new()
        foreach ($source in @($item, $(if ($item['properties'] -is [System.Collections.IDictionary]) { $item['properties'] } else { $null }))) {
            if ($source -isnot [System.Collections.IDictionary]) { continue }
            foreach ($key in @('id', 'name', 'connectionId', 'connectionName')) {
                if ($source.Contains($key) -and $source[$key] -is [string] -and -not [string]::IsNullOrWhiteSpace($source[$key])) {
                    $candidates.Add(([string]$source[$key]).Trim())
                }
            }
        }
        foreach ($candidate in $candidates) {
            if ($candidate -ieq $normalizedConnectionId -or $candidate.EndsWith("/$normalizedConnectionId", [System.StringComparison]::OrdinalIgnoreCase)) {
                $matchingConnections.Add($item)
                break
            }
        }
    }
    if ($matchingConnections.Count -eq 0) {
        return [pscustomobject]@{ Status = 'Missing'; Connection = $null; Reason = 'The target environment connection list did not contain a matching connection.' }
    }
    if ($matchingConnections.Count -gt 1) {
        return [pscustomobject]@{ Status = 'Unassessable'; Connection = $null; Reason = 'Multiple target connections matched the configured connection ID.' }
    }

    $item = $matchingConnections[0]
    $properties = if ($item['properties'] -is [System.Collections.IDictionary]) { $item['properties'] } else { @{} }
    $readString = {
        param($source, [string[]]$keys)
        if ($source -isnot [System.Collections.IDictionary]) { return '' }
        foreach ($key in $keys) {
            if ($source.Contains($key) -and $source[$key] -is [string] -and -not [string]::IsNullOrWhiteSpace($source[$key])) {
                return [string]$source[$key]
            }
        }
        return ''
    }
    $connectorId = & $readString $properties @('connectorId', 'connectorName', 'connector', 'apiId', 'apiName')
    if ([string]::IsNullOrWhiteSpace($connectorId)) {
        $connectorId = & $readString $item @('connectorId', 'connectorName', 'connector', 'apiId', 'apiName')
    }
    if ($connectorId -match '/apis/([^/?#]+)') {
        $connectorId = $Matches[1]
    }

    $statusValues = [System.Collections.Generic.List[string]]::new()
    $ready = $null
    foreach ($source in @($properties, $item)) {
        if ($source -isnot [System.Collections.IDictionary]) { continue }
        if ($source.Contains('ready') -and $source['ready'] -is [bool]) {
            $ready = [bool]$source['ready']
        }
        if (-not $source.Contains('status')) { continue }
        $rawStatus = $source['status']
        foreach ($entry in @($rawStatus)) {
            if ($entry -is [string] -and -not [string]::IsNullOrWhiteSpace($entry)) {
                $statusValues.Add($entry.Trim())
            }
            elseif ($entry -is [System.Collections.IDictionary] -and $entry.Contains('status') -and $entry['status'] -is [string] -and -not [string]::IsNullOrWhiteSpace($entry['status'])) {
                $statusValues.Add(([string]$entry['status']).Trim())
            }
        }
    }
    $statusText = (@($statusValues | Select-Object -Unique) -join '; ')
    if ([string]::IsNullOrWhiteSpace($connectorId)) {
        return [pscustomobject]@{ Status = 'Unassessable'; Connection = $null; Reason = 'The connection list entry contained no connector metadata.' }
    }
    if ([string]::IsNullOrWhiteSpace($statusText) -and $null -eq $ready) {
        return [pscustomobject]@{ Status = 'Unassessable'; Connection = $null; Reason = 'The connection list entry contained no readiness status.' }
    }
    return [pscustomobject]@{
        Status     = 'Known'
        Connection = @{
            connectorId = $connectorId
            status      = $statusText
            ready       = $ready
        }
        Reason     = ''
    }
}

function Invoke-CmrDeploymentPreflight {
    <#
    .SYNOPSIS
        Validates CMR artifacts, governance, access, connections and roles before deployment mutation.
    .DESCRIPTION
        Returns findings with the shared assurance shape. All configured apps are
        inspected before a caller changes the target, and errors never include
        connection IDs, secrets, emails or object IDs.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][System.Collections.IDictionary]$Config,
        [Parameter(Mandatory)][string]$ArtifactsPath,
        [Parameter()][AllowNull()][System.Collections.IDictionary]$EnvironmentContext = @{}
    )

    $findings = [System.Collections.Generic.List[object]]::new()
    $add = {
        param($AppKey, $Name, $Category, $Status, $Message, $Remediation = '')
        $suffix = if ([string]::IsNullOrWhiteSpace([string]$AppKey)) { '' } else { ".$AppKey" }
        $findings.Add((New-CmrPreflightFinding -Id "cmr.$Name$suffix" -Category $Category -Status $Status -Message $Message -Remediation $Remediation))
    }

    try {
        $entries = @(Get-CmrAppEntry -Config $Config -BaseDirectory $ArtifactsPath)
    }
    catch {
        & $add '' 'configuration' 'Configuration' 'Blocked' "CMR configuration is invalid: $(ConvertTo-CmrSafeMessage -Message ([string]$_.Exception.Message))" 'Correct cmrApps configuration and retry.'
        return [pscustomobject]@{ Findings = @($findings.ToArray()) }
    }
    if ($entries.Count -eq 0) {
        return [pscustomobject]@{ Findings = @($findings.ToArray()) }
    }

    try {
        $environmentId = Resolve-CmrEnvironmentId -EnvironmentContext $EnvironmentContext -RequireEnvironmentVariable:(-not (Test-AlmRequiresDataverse -Config $Config))
    }
    catch {
        & $add '' 'environment' 'Access' 'Blocked' "CMR environment could not be resolved: $(ConvertTo-CmrSafeMessage -Message ([string]$_.Exception.Message))" 'Connect to the target environment or set POWER_PLATFORM_ENVIRONMENT_ID.'
        return [pscustomobject]@{ Findings = @($findings.ToArray()) }
    }

    $plans = [System.Collections.Generic.List[object]]::new()
    $targetNames = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    $liquidVersion = Get-AlmNuGetDependencyVersion -Config $Config -PackageId 'DotLiquid' -DefaultVersion '2.3.260'
    foreach ($entry in $entries) {
        $prefix = $entry.Key
        $artifactAppPath = $entry.AppPath
        $manifest = $null
        $mode = $entry.DeploymentMode
        $displayName = ''
        $connectionMap = @{}
        $packageContext = $null
        try {
            $artifactAppPath = Assert-CodeAppPathHasNoReparsePoint -BaseDirectory $ArtifactsPath -Path $artifactAppPath
            $manifest = Read-CmrArtifactManifest -AppArtifactPath $artifactAppPath
            $mode = [string]$manifest['deploymentMode']
            if ($entry.DeploymentMode -ne $mode) {
                throw "Configured deploymentMode '$($entry.DeploymentMode)' for '$($entry.RelativePath)' does not match the built artifact '$mode'; rebuild after changing cmrApps."
            }
            $artifactCloud = Assert-CmrCloud -Cloud ([string]$manifest['cloud']) -SettingName 'cmr-app.json cloud'
            $configuredCloud = Resolve-CmrCloud -ConfiguredCloud ([string]$Config['cloud'])
            if ($artifactCloud -cne $configuredCloud) {
                throw "CMR artifact for '$($entry.RelativePath)' was built for cloud '$artifactCloud' but the configuration selects '$configuredCloud'. Rebuild the artifact after changing cloud."
            }
            $manifestDisplayName = [string]$manifest['targetDisplayName']
            if (-not [string]::IsNullOrWhiteSpace($entry.DisplayName) -and $entry.DisplayName -ne $manifestDisplayName) {
                throw "Configured displayName for '$($entry.RelativePath)' does not match the built artifact; rebuild after changing cmrApps."
            }
            $displayTemplate = if ([string]::IsNullOrWhiteSpace($entry.DisplayName)) { $manifestDisplayName } else { $entry.DisplayName }
            $resolvedName = Resolve-ConfiguredSettingValue -Value $displayTemplate -SettingMapName 'cmrApps' -SettingName "displayName for CMR app '$($entry.Key)'" -LiquidVersion $liquidVersion
            $displayName = ([string]$resolvedName).Trim()
            if ([string]::IsNullOrWhiteSpace($displayName)) {
                throw "CMR displayName for '$($entry.RelativePath)' resolved to an empty value."
            }
            if (-not $targetNames.Add($displayName)) {
                throw "Duplicate resolved CMR display name '$displayName'."
            }
            $connectionMap = Get-CmrConnectionReferenceMap -Key $entry.Key
            $resolvedOverrides = Resolve-CmrDeploymentOverride -Entry $entry -Manifest $manifest -AppArtifactPath $artifactAppPath -LiquidVersion $liquidVersion
            $packageContext = Get-CmrTargetProjectConfig -Manifest $manifest -TargetDisplayName $displayName -AppId ([guid]::Empty.ToString()) -EnvironmentId $environmentId -DeploymentMode $mode -ConnectionReferenceOverrides $connectionMap -ConnectionReferenceMetadataOverrides $resolvedOverrides.ConnectionReferenceMetadataOverrides -AppSettingsOverrides $resolvedOverrides.AppSettingsOverrides -AppKey $entry.Key
            $rolePlan = Get-CmrAppRoleAssignmentPlan -AppKey $entry.Key -DeploymentMode $mode -RoleAssignmentRules @($entry.RoleAssignmentRules) -LiquidVersion $liquidVersion
            $roleCount = @($rolePlan.App.Keys).Count + @($rolePlan.Repository.Keys).Count
            if ($roleCount -gt 0) {
                & $add $prefix 'principals' 'Roles and principals' 'Unassessable' "Principal directory existence and unsupported principal kinds for app '$prefix' cannot be checked without a directory lookup; configured principal shapes were validated." 'Confirm configured principals exist and are supported by the CMR role before deployment.'
            }
            $plans.Add([pscustomobject]@{
                    Entry          = $entry
                    Manifest       = $manifest
                    Mode           = $mode
                    DisplayName    = $displayName
                    ConnectionMap  = $connectionMap
                    RolePlan       = $rolePlan
                    PackageContext = $packageContext
                })
        }
        catch {
            & $add $prefix 'app' 'Configuration' 'Blocked' "CMR app '$prefix' failed readiness validation: $(ConvertTo-CmrSafeMessage -Message ([string]$_.Exception.Message))" 'Correct the CMR configuration or rebuild the artifact, then retry.'
        }
    }
    if ($plans.Count -ne $entries.Count) {
        return [pscustomobject]@{ Findings = @($findings.ToArray()) }
    }

    $appListCache = @{}
    foreach ($plan in $plans) {
        $key = $plan.Entry.Key
        $permission = if ($plan.Mode -eq 'artifact') { 'Repositories.MicrosoftApps.Play.Read' } else { 'Repositories.Repositories.Write' }
        $targetExists = $false
        $targetMatches = @()
        try {
            if (-not $appListCache.ContainsKey($permission)) {
                $appListCache[$permission] = @(Get-CmrApiAppList -EnvironmentId $environmentId -Permission $permission)
            }
            $appList = @($appListCache[$permission])
            $targetMatches = @($appList | Where-Object { $_ -is [System.Collections.IDictionary] -and [string]$_['displayName'] -ieq $plan.DisplayName })
            if ($targetMatches.Count -gt 1) {
                & $add $key 'targetApp' 'Access' 'Blocked' "Multiple CMR target apps named '$($plan.DisplayName)' exist in the target environment." 'Remove or rename the duplicate target apps before deploying.'
                continue
            }
            if ($targetMatches.Count -eq 0) {
                & $add $key 'targetApp' 'Access' 'Unassessable' "CMR target app '$($plan.DisplayName)' does not exist in the target environment; deployment will need to create it." 'Pre-create the target app and grant the pipeline identity Contributor access when creation is not permitted.'
            }
            else {
                $targetExists = $true
                try {
                    $null = Get-CmrTargetApp -TargetDisplayName $plan.DisplayName -DeploymentMode $plan.Mode -EnvironmentId $environmentId
                    & $add $key 'targetApp' 'Access' 'Passed' "CMR target app '$($plan.DisplayName)' is visible and has the expected repository type."
                }
                catch {
                    & $add $key 'targetApp' 'Access' 'Blocked' "CMR target app '$($plan.DisplayName)' is not deployable: $(ConvertTo-CmrSafeMessage -Message ([string]$_.Exception.Message))" 'Correct the target app repository type or display name and retry.'
                }
            }
        }
        catch {
            & $add $key 'appList' 'Access' 'Blocked' "The deployment identity could not list CMR apps in the target environment: $(ConvertTo-CmrSafeMessage -Message ([string]$_.Exception.Message))" 'Grant the pipeline identity access to list CMR apps in the target environment.'
        }

        if (-not $targetExists -and $targetMatches.Count -eq 0) {
            $creationSetting = Get-CmrPreflightGovernanceSetting -EnvironmentId $environmentId -SettingName 'ManagedApps_AppCreationFromCLI'
            if ($creationSetting.Status -eq 'Known' -and $creationSetting.Value -eq $false) {
                & $add $key 'governance.appCreation' 'Governance' 'Blocked' "ManagedApps_AppCreationFromCLI is disabled in the target environment for '$key'." 'Enable ManagedApps_AppCreationFromCLI in Copilot Governance or pre-create the target app.'
            }
            elseif ($creationSetting.Status -eq 'Unassessable') {
                & $add $key 'governance.appCreation' 'Governance' 'Unassessable' "ManagedApps_AppCreationFromCLI could not be assessed for '$key': $($creationSetting.Reason)" 'Confirm the setting is enabled in Copilot Governance or pre-create the target app.'
            }
            else {
                & $add $key 'governance.appCreation' 'Governance' 'Passed' 'ManagedApps_AppCreationFromCLI is enabled.'
            }
        }
        if ($plan.Mode -eq 'artifact') {
            $externalSetting = Get-CmrPreflightGovernanceSetting -EnvironmentId $environmentId -SettingName 'ManagedApps_AllowExternalArtifactDeploy'
            if ($externalSetting.Status -eq 'Known' -and $externalSetting.Value -eq $false) {
                & $add $key 'governance.externalArtifact' 'Governance' 'Blocked' "ManagedApps_AllowExternalArtifactDeploy is disabled in the target environment for '$key'." 'Enable external artifact deployment in the target environment and retry.'
            }
            elseif ($externalSetting.Status -eq 'Unassessable') {
                & $add $key 'governance.externalArtifact' 'Governance' 'Unassessable' "ManagedApps_AllowExternalArtifactDeploy could not be assessed for '$key': $($externalSetting.Reason)" 'Confirm external artifact deployment is enabled in the target environment.'
            }
            else {
                & $add $key 'governance.externalArtifact' 'Governance' 'Passed' 'ManagedApps_AllowExternalArtifactDeploy is enabled.'
            }
        }

        foreach ($referenceName in @($plan.ConnectionMap.Keys | Sort-Object)) {
            $manifestEntry = @(@($plan.Manifest['connectionReferences']) | Where-Object { $null -ne $_ -and [string]$_['name'] -ieq [string]$referenceName } | Select-Object -First 1)
            if ($manifestEntry.Count -eq 0 -or -not [bool]$manifestEntry[0]['usedSharedConnection']) { continue }
            $connectionId = [string]$plan.ConnectionMap[$referenceName]
            $lookup = Get-CmrPreflightTargetConnection -EnvironmentId $environmentId -ConnectionId $connectionId
            if ($lookup.Status -eq 'Missing') {
                & $add $key "connection.$referenceName" 'Connections' 'Blocked' "Target connection for reference '$referenceName' was not found in the target environment." 'Create or select an existing shared connection in the target environment and update the reference mapping.'
                continue
            }
            if ($lookup.Status -eq 'Unassessable') {
                & $add $key "connection.$referenceName" 'Connections' 'Unassessable' "Connection readiness for reference '$referenceName' could not be assessed: $($lookup.Reason)" 'Confirm the target shared connection exists, uses the expected connector and is connected.'
                continue
            }
            $actualConnector = [string]$lookup.Connection['connectorId']
            $expectedConnector = [string]$manifestEntry[0]['connectorId']
            if (-not [string]::IsNullOrWhiteSpace($actualConnector) -and $actualConnector -ine $expectedConnector) {
                & $add $key "connection.$referenceName" 'Connections' 'Blocked' "Target connection for reference '$referenceName' uses a different connector than the app expects." 'Select a target connection for the connector expected by the connection reference.'
                continue
            }
            $statusText = [string]$lookup.Connection['status']
            $isReady = $lookup.Connection['ready']
            if ($statusText -match 'error|failed|disconnected|needs.?consent|not.?connected' -or ($isReady -is [bool] -and -not $isReady)) {
                & $add $key "connection.$referenceName" 'Connections' 'Blocked' "Target connection for reference '$referenceName' is not ready." 'Reconnect or repair the target shared connection and retry.'
                continue
            }
            & $add $key "connection.$referenceName" 'Connections' 'Passed' "Target connection for reference '$referenceName' exists and is ready."
        }

        foreach ($scopePlan in @(@{ Scope = 'app'; Roles = $plan.RolePlan.App }, @{ Scope = 'repository'; Roles = $plan.RolePlan.Repository })) {
            $roleNames = @($scopePlan.Roles.Keys | ForEach-Object { [string]$_ })
            if ($roleNames.Count -eq 0) { continue }
            $definitions = Get-CmrPreflightRoleDefinition -EnvironmentId $environmentId -Scope ([string]$scopePlan.Scope)
            if ($definitions.Status -eq 'Unassessable') {
                & $add $key "roles.$($scopePlan.Scope)" 'Roles and principals' 'Unassessable' "Configured $($scopePlan.Scope) roles could not be validated against the known CMR platform roles: $($definitions.Reason)" 'Confirm the configured role names are valid platform roles for this scope.'
                continue
            }
            foreach ($roleName in $roleNames) {
                if ($definitions.Names -notcontains $roleName) {
                    & $add $key "role.$roleName" 'Roles and principals' 'Blocked' "Configured $($scopePlan.Scope) role '$roleName' is not a supported CMR platform role." 'Use MicrosoftAppReader, MicrosoftAppContributor, MicrosoftAppTestOperator, RepositoryContributor or RepositoryOwner as appropriate for the scope.'
                }
                else {
                    & $add $key "role.$roleName" 'Roles and principals' 'Passed' "Configured $($scopePlan.Scope) role '$roleName' exists."
                }
            }
        }
    }

    return [pscustomobject]@{ Findings = @($findings.ToArray()) }
}
