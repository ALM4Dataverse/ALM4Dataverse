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
        Reads one CMR governance setting where the preview API allows it.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][string]$EnvironmentId,
        [Parameter(Mandatory)][string]$SettingName
    )

    try {
        $response = Invoke-CmrApi -EnvironmentId $EnvironmentId -Method GET -Path "/copilotgovernance/environments/$EnvironmentId/settings?api-version=2024-10-01" -Operation "governance setting '$SettingName'"
    }
    catch {
        return [pscustomobject]@{ Status = 'Unassessable'; Value = $null; Reason = (ConvertTo-CmrSafeMessage -Message ([string]$_.Exception.Message)) }
    }
    if ($response -isnot [System.Collections.IDictionary]) {
        return [pscustomobject]@{ Status = 'Unassessable'; Value = $null; Reason = 'The governance settings response was not a JSON object.' }
    }
    $settings = if ($response.Contains('settings') -and $response['settings'] -is [System.Collections.IDictionary]) { $response['settings'] } else { $response }
    foreach ($key in @($settings.Keys)) {
        if ([string]$key -ieq $SettingName) {
            $entry = $settings[$key]
            $value = if ($entry -is [System.Collections.IDictionary] -and $entry.Contains('value')) { $entry['value'] } else { $entry }
            if ($value -is [bool]) {
                return [pscustomobject]@{ Status = 'Known'; Value = $value; Reason = '' }
            }
            return [pscustomobject]@{ Status = 'Unassessable'; Value = $null; Reason = "Setting '$SettingName' did not return a Boolean value." }
        }
    }
    return [pscustomobject]@{ Status = 'Unassessable'; Value = $null; Reason = "Setting '$SettingName' was not returned by the governance API." }
}

function Get-CmrPreflightRoleDefinition {
    <#
    .SYNOPSIS
        Reads available CMR role definitions for an app or repository scope.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][string]$EnvironmentId,
        [Parameter(Mandatory)][ValidateSet('app', 'repository')][string]$Scope
    )

    try {
        $response = Invoke-CmrApi -EnvironmentId $EnvironmentId -Method GET -Path "/appframework/roleDefinitions?api-version=1&scope=$Scope" -Operation "role definitions"
    }
    catch {
        return [pscustomobject]@{ Status = 'Unassessable'; Names = @(); Reason = (ConvertTo-CmrSafeMessage -Message ([string]$_.Exception.Message)) }
    }
    $items = if ($response -is [System.Collections.IDictionary] -and $response.Contains('value')) { @($response['value']) } elseif ($response -is [System.Collections.IEnumerable] -and $response -isnot [System.Collections.IDictionary] -and $response -isnot [string]) { @($response) } else { @() }
    $names = [System.Collections.Generic.List[string]]::new()
    foreach ($item in $items) {
        if ($item -is [string]) {
            $names.Add($item)
        }
        elseif ($item -is [System.Collections.IDictionary]) {
            foreach ($key in @('roleName', 'name', 'displayName', 'id')) {
                if ($item.Contains($key) -and -not [string]::IsNullOrWhiteSpace([string]$item[$key])) {
                    $names.Add([string]$item[$key])
                    break
                }
            }
        }
    }
    if ($names.Count -eq 0) {
        return [pscustomobject]@{ Status = 'Unassessable'; Names = @(); Reason = 'The role definition response contained no role names.' }
    }
    return [pscustomobject]@{ Status = 'Known'; Names = @($names.ToArray()); Reason = '' }
}

function Get-CmrPreflightTargetConnection {
    <#
    .SYNOPSIS
        Reads target shared-connection readiness where the preview API allows it.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][string]$EnvironmentId,
        [Parameter(Mandatory)][string]$ConnectionId
    )

    try {
        $connectionPath = '/connections/' + $ConnectionId + '?api-version=1'
        $response = Invoke-CmrApi -EnvironmentId $EnvironmentId -Method GET -Path $connectionPath -Operation 'connection readiness'
    }
    catch {
        return [pscustomobject]@{ Status = 'Unassessable'; Connection = $null; Reason = (ConvertTo-CmrSafeMessage -Message ([string]$_.Exception.Message)) }
    }
    if ($response -isnot [System.Collections.IDictionary]) {
        return [pscustomobject]@{ Status = 'Unassessable'; Connection = $null; Reason = 'The connection response was not a JSON object.' }
    }
    if ($response.Count -eq 0) {
        return [pscustomobject]@{ Status = 'Unassessable'; Connection = $null; Reason = 'The connection response contained no readiness metadata.' }
    }
    $hasReadinessData = $false
    foreach ($propertyName in @('connectorId', 'connectorName', 'connector', 'status', 'ready')) {
        if ($response.Contains($propertyName) -and $null -ne $response[$propertyName] -and -not [string]::IsNullOrWhiteSpace([string]$response[$propertyName])) {
            $hasReadinessData = $true
            break
        }
    }
    if (-not $hasReadinessData) {
        return [pscustomobject]@{ Status = 'Unassessable'; Connection = $null; Reason = 'The connection response contained no connector or readiness status.' }
    }
    return [pscustomobject]@{ Status = 'Known'; Connection = $response; Reason = '' }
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
            if ($lookup.Status -eq 'Unassessable') {
                & $add $key "connection.$referenceName" 'Connections' 'Unassessable' "Connection readiness for reference '$referenceName' could not be assessed: $($lookup.Reason)" 'Confirm the target shared connection exists, uses the expected connector and is connected.'
                continue
            }
            $actualConnector = ''
            foreach ($propertyName in @('connectorId', 'connectorName', 'connector')) {
                if ($lookup.Connection.Contains($propertyName) -and -not [string]::IsNullOrWhiteSpace([string]$lookup.Connection[$propertyName])) {
                    $actualConnector = [string]$lookup.Connection[$propertyName]
                    if ($actualConnector -match '/apis/([^/]+)$') { $actualConnector = $Matches[1] }
                    break
                }
            }
            $expectedConnector = [string]$manifestEntry[0]['connectorId']
            if (-not [string]::IsNullOrWhiteSpace($actualConnector) -and $actualConnector -ine $expectedConnector) {
                & $add $key "connection.$referenceName" 'Connections' 'Blocked' "Target connection for reference '$referenceName' uses a different connector than the app expects." 'Select a target connection for the connector expected by the connection reference.'
                continue
            }
            $statusText = ''
            if ($lookup.Connection.Contains('status') -and -not [string]::IsNullOrWhiteSpace([string]$lookup.Connection['status'])) {
                $statusText = [string]$lookup.Connection['status']
            }
            if ($statusText -match 'error|failed|disconnected|needs.?consent|not.?connected' -or ($lookup.Connection.Contains('ready') -and $lookup.Connection['ready'] -eq $false)) {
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
                & $add $key "roles.$($scopePlan.Scope)" 'Roles and principals' 'Unassessable' "Configured $($scopePlan.Scope) roles could not be validated against platform role definitions: $($definitions.Reason)" 'Confirm the configured role names are valid platform roles for this scope.'
                continue
            }
            foreach ($roleName in $roleNames) {
                if ($definitions.Names -notcontains $roleName) {
                    & $add $key "role.$roleName" 'Roles and principals' 'Blocked' "Configured $($scopePlan.Scope) role '$roleName' is not a valid platform role definition." 'Use an actual platform role name such as MicrosoftAppReader, MicrosoftAppContributor or RepositoryContributor.'
                }
                else {
                    & $add $key "role.$roleName" 'Roles and principals' 'Passed' "Configured $($scopePlan.Scope) role '$roleName' exists."
                }
            }
        }
    }

    return [pscustomobject]@{ Findings = @($findings.ToArray()) }
}
