function Get-SetupConfigurationSettingCatalog {
    <#
    .SYNOPSIS
        Returns the maintained catalog of organization table and OrgDbOrgSettings entries.
    .DESCRIPTION
        Organization settings are sourced from the documented public catalog and OrgDbOrgSettings
        entries are sourced from the community XML catalog. Power Platform settings are discovered
        from the connected DEV environment instead of being maintained as a potentially stale list.
    #>
    [CmdletBinding()]
    [OutputType([System.Array])]
    param()

    @(
        [pscustomobject]@{ Type = 'organizationSettings'; Name = 'iscustomcontrolsincanvasappsenabled'; ValueType = 'Boolean'; Description = 'Enables custom controls in canvas apps.' }
        [pscustomobject]@{ Type = 'organizationSettings'; Name = 'isemailmonitoringallowed'; ValueType = 'Boolean'; Description = 'Allows email monitoring for the organization.' }
        [pscustomobject]@{ Type = 'organizationSettings'; Name = 'maxrecordsforretrieval'; ValueType = 'Integer'; Description = 'Maximum records returned by a retrieval operation.' }

        if (-not [string]::IsNullOrWhiteSpace($script:SetupOrgDbOrgSettingsCatalogXml)) {
            $catalogXmlText = $script:SetupOrgDbOrgSettingsCatalogXml.TrimStart([char]0xfeff)
            $catalogXml = [xml]$catalogXmlText
            foreach ($setting in @($catalogXml.defaultOrgSettings.orgSetting)) {
                if ([string]$setting.isOrganizationAttribute -eq 'true') { continue }
                $valueType = switch ([string]$setting.settingType) {
                    'Boolean' { 'Boolean' }
                    'Number' { 'Number' }
                    default { 'Text' }
                }
                [pscustomobject]@{
                    Type        = 'orgDbOrgSettings'
                    Name        = [string]$setting.name
                    ValueType   = $valueType
                    Description = ([string]$setting.description -replace '<[^>]+>', '')
                }
            }
        }
    )
}

function Get-SetupConfigurationSettingValueType {
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter()][AllowNull()][object]$Value)

    if ($Value -is [bool]) { return 'Boolean' }
    if ($Value -is [byte] -or $Value -is [int16] -or $Value -is [int32] -or $Value -is [int64]) { return 'Integer' }
    if ($Value -is [decimal] -or $Value -is [double] -or $Value -is [single]) { return 'Number' }
    return 'Text'
}

function Get-SetupConfigurationSettingRuntimeEntries {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Returns the runtime catalog entries for one setting type.')]
    [CmdletBinding()]
    [OutputType([System.Array])]
    [OutputType([object[]])]
    param(
        [Parameter()][AllowNull()][object]$Value,
        [Parameter()][ValidateSet('orgDbOrgSettings', 'powerPlatformSettings')][string]$Type
    )

    if ($null -eq $Value) { return @() }
    @(
        foreach ($property in @($Value.PSObject.Properties)) {
            if ([string]::IsNullOrWhiteSpace([string]$property.Name)) { continue }
            if ($property.Name -in @('id', 'tenantId')) { continue }
            [pscustomobject]@{
                Type        = $Type
                Name        = [string]$property.Name
                ValueType   = Get-SetupConfigurationSettingValueType -Value $property.Value
                Description = "Discovered from the DEV environment's $Type metadata."
            }
        }
    )
}

function Get-SetupConfigurationSettingMaps {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Returns the six configuration setting maps as a group.')]
    [CmdletBinding()]
    [OutputType([System.Collections.Specialized.OrderedDictionary])]
    param(
        [Parameter()][AllowNull()][System.Collections.IDictionary]$Configuration
    )

    $maps = [ordered]@{}
    foreach ($mapName in @('organizationSettings', 'orgDbOrgSettings', 'powerPlatformSettings',
            'postDeployOrganizationSettings', 'postDeployOrgDbOrgSettings', 'postDeployPowerPlatformSettings')) {
        $value = if ($Configuration -and $Configuration.Contains($mapName)) { $Configuration[$mapName] } else { @{} }
        $map = [ordered]@{}
        if ($value -is [System.Collections.IDictionary]) {
            foreach ($key in $value.Keys) {
                $map[$key] = $value[$key]
            }
        }
        $maps[$mapName] = $map
    }
    return $maps
}

function Get-SetupConfigurationSettingsSummary {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Summarizes the collection of configuration setting maps.')]
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter()][AllowNull()][System.Collections.IDictionary]$Settings)

    $count = 0
    foreach ($map in @($Settings.Values)) { $count += @($map.Keys).Count }
    if ($count -eq 0) { return 'No organization or Power Platform settings configured' }
    return "$count organization/Power Platform setting(s) configured"
}

function Get-SetupConfigurationSettingMenuItems {
    <#
    .SYNOPSIS
        Creates selectable entries for configured organization and Power Platform settings.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Returns selectable menu items for the configured settings collection.')]
    [CmdletBinding()]
    [OutputType([object[]])]
    param([Parameter()][AllowNull()][System.Collections.IDictionary]$Settings)

    $menuItems = @()
    foreach ($mapName in $Settings.Keys) {
        foreach ($name in $Settings[$mapName].Keys) {
            $value = [string]$Settings[$mapName][$name]
            $menuItems += [pscustomobject]@{
                Label  = "$mapName`: $name = $value"
                Depth  = 1
                Target = [pscustomobject]@{
                    Kind    = 'ConfigurationSetting'
                    MapName = [string]$mapName
                    Name    = [string]$name
                }
            }
        }
    }
    return $menuItems
}

function Get-SetupConfigurationSettingValueGuidance {
    [CmdletBinding()]
    [OutputType([System.Array])]
    param([Parameter()][string]$ValueType = 'Text')

    @(
        switch ($ValueType) {
            'Boolean' { 'Enter $true or $false.'; break }
            'Integer' { 'Enter a whole number without quotes.'; break }
            'Number' { 'Enter a number without quotes.'; break }
            default { 'Enter text without surrounding quotes.' }
        }
        'An empty string is valid when no value is required.'
        'Use $(ENV_VAR) as the whole value or inside text to resolve it per environment.'
    )
}

function Get-SetupConfigurationSettingDevDefaults {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Returns defaults for the configured setting types.')]
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter()][string]$EnvironmentUrl,
        [Parameter()][string]$TenantId
    )

    $defaults = [ordered]@{
        organizationSettings = @{}
        orgDbOrgSettings = @{}
        powerPlatformSettings = @{}
        Catalog = @(Get-SetupConfigurationSettingCatalog)
    }
    if ([string]::IsNullOrWhiteSpace($EnvironmentUrl) -or $null -eq (Get-Command Get-DataverseConnection -ErrorAction SilentlyContinue)) {
        return [pscustomobject]$defaults
    }

    try {
        $tokenCallback = Get-SetupAccessTokenCallback -ResourceUrl $EnvironmentUrl -TenantId $TenantId
        $connection = Get-DataverseConnection -Url $EnvironmentUrl -AccessToken $tokenCallback
        try {
            $organization = Get-DataverseRecord -Connection $connection -TableName 'organization' -Columns '*' | Select-Object -First 1
            foreach ($property in @($organization.PSObject.Properties)) {
                $defaults.organizationSettings[[string]$property.Name] = $property.Value
            }
        }
        catch {
            Write-Host "Could not read DEV organization settings from '$EnvironmentUrl': $($_.Exception.Message)" -ForegroundColor Yellow
        }

        $orgDbSettings = [pscustomobject]@{}
        try {
            $orgDbSettings = Get-DataverseOrganizationSettings -Connection $connection -OrgDbOrgSettings
            foreach ($property in @($orgDbSettings.PSObject.Properties)) {
                $defaults.orgDbOrgSettings[[string]$property.Name] = $property.Value
            }
        }
        catch {
            Write-Host "Could not read DEV OrgDbOrgSettings from '$EnvironmentUrl': $($_.Exception.Message)" -ForegroundColor Yellow
        }

        $powerPlatformSettings = [pscustomobject]@{}
        try {
            $whoAmI = Get-DataverseWhoAmI -Connection $connection
            $organizationId = [string]$whoAmI.OrganizationId
            if ([string]::IsNullOrWhiteSpace($organizationId)) {
                throw 'Dataverse WhoAmI returned no organization ID.'
            }

            $powerPlatformTokenCallback = Get-SetupAccessTokenCallback `
                -ResourceUrl 'https://api.powerplatform.com' `
                -TenantId $TenantId
            $powerPlatformToken = & $powerPlatformTokenCallback 'https://api.powerplatform.com'
            $encodedFilter = [System.Uri]::EscapeDataString("dataverseId eq '$organizationId'")
            $environmentResponse = Invoke-RestMethod `
                -Uri "https://api.powerplatform.com/environmentmanagement/environments?%24filter=$encodedFilter&%24select=id,dataverseId&%24top=2&api-version=2024-10-01" `
                -Method Get `
                -Headers @{ Authorization = "Bearer $powerPlatformToken" } `
                -ErrorAction Stop
            $environmentId = [string](@($environmentResponse.value)[0].id)
            if ([string]::IsNullOrWhiteSpace($environmentId)) {
                throw 'The Power Platform API did not return an environment ID for the DEV organization.'
            }

            $settingsResponse = Invoke-RestMethod `
                -Uri "https://api.powerplatform.com/environmentmanagement/environments/$environmentId/settings?api-version=2024-10-01" `
                -Method Get `
                -Headers @{ Authorization = "Bearer $powerPlatformToken" } `
                -ErrorAction Stop
            $powerPlatformSettings = @($settingsResponse.objectResult)[0]
            foreach ($property in @($powerPlatformSettings.PSObject.Properties)) {
                $defaults.powerPlatformSettings[[string]$property.Name] = $property.Value
            }
        }
        catch {
            Write-Host "Could not read DEV Power Platform settings from '$EnvironmentUrl': $($_.Exception.Message)" -ForegroundColor Yellow
        }

        $catalogByName = @{}
        foreach ($entry in @(
                (Get-SetupConfigurationSettingCatalog)
                (Get-SetupConfigurationSettingRuntimeEntries -Value $orgDbSettings -Type orgDbOrgSettings)
                (Get-SetupConfigurationSettingRuntimeEntries -Value $powerPlatformSettings -Type powerPlatformSettings)
            )) {
            $catalogByName["$($entry.Type)|$($entry.Name)".ToLowerInvariant()] = $entry
        }
        $defaults.Catalog = @($catalogByName.Values)
    }
    catch {
        Write-Host "Could not read DEV settings from '$EnvironmentUrl': $($_.Exception.Message)" -ForegroundColor Yellow
    }
    return [pscustomobject]$defaults
}

function Invoke-SetupConfigurationSettingsEditor {
    <#
    .SYNOPSIS
        Manages all supported organization and Power Platform setting maps in one menu.
    .DESCRIPTION
        The property picker is searchable and shows catalog metadata in guidance.
        Existing values are the DEV defaults when available; values can contain
        $(ENV_VAR) placeholders for per-environment values.
    #>
    [CmdletBinding()]
    param(
        [Parameter()][AllowNull()][System.Collections.IDictionary]$InitialSettings = @{},
        [Parameter()][string]$DevEnvironmentUrl,
        [Parameter()][string]$TenantId,
        [Parameter()][string]$HelpDocRelativePath,
        [Parameter()][string]$HelpRef,
        [Parameter()][AllowNull()][object]$InitialEditTarget
    )

    $settings = Get-SetupConfigurationSettingMaps -Configuration $InitialSettings
    $devMetadata = Get-SetupConfigurationSettingDevDefaults -EnvironmentUrl $DevEnvironmentUrl -TenantId $TenantId
    $catalog = @($devMetadata.Catalog)
    $readTextCommand = Get-SetupCommandBinding -Name Read-TextWithDefault
    $manageConfiguredSetting = {
        param($target)

        if ($null -eq $target -or
            -not $settings.Contains($target.MapName) -or
            -not $settings[$target.MapName].Contains($target.Name)) {
            return
        }

        $metadata = @($catalog | Where-Object {
                $_.Type -eq $target.MapName -or
                ("postDeploy$($_.Type.Substring(0, 1).ToUpperInvariant())$($_.Type.Substring(1))" -eq $target.MapName)
            } | Where-Object { $_.Name -ieq $target.Name } | Select-Object -First 1)
        $valueGuidance = Get-SetupConfigurationSettingValueGuidance `
            -ValueType $(if ($metadata.Count -gt 0) { [string]$metadata[0].ValueType } else { 'Text' })

        $isPostDeploy = $target.MapName -like 'postDeploy*'
        $baseMapName = if ($isPostDeploy) {
            $target.MapName.Substring('postDeploy'.Length, 1).ToLowerInvariant() +
                $target.MapName.Substring('postDeploy'.Length + 1)
        }
        else {
            [string]$target.MapName
        }
        $toggleMapName = if ($isPostDeploy) { $baseMapName } else { "postDeploy$($baseMapName.Substring(0, 1).ToUpperInvariant())$($baseMapName.Substring(1))" }
        $toggleLabel = if ($isPostDeploy) { 'Move to before deployment' } else { 'Move to after post-deployment hook' }
        $action = Select-FromMenu `
            -Title "Manage setting: $($target.MapName): $($target.Name) = $([string]$settings[$target.MapName][$target.Name])" `
            -Items @('Edit setting', 'Remove setting', $toggleLabel, 'Cancel') `
            -PromptGuidanceLines @(
                'Edit keeps the setting in the selected deployment phase.',
                'Remove deletes the setting from the configuration.'
            ) `
            -PromptGuidanceDocRelativePath $HelpDocRelativePath `
            -PromptGuidanceRef $HelpRef
        if ($null -eq $action -or $action -eq 3) {
            return
        }

        if ($action -eq 0) {
            $value = & $readTextCommand `
                -Prompt "$($target.Name) value" `
                -DefaultValue ([string]$settings[$target.MapName][$target.Name]) `
                -PromptGuidanceLines $valueGuidance `
                -AllowEmpty
            $settings[$target.MapName][$target.Name] = $value
        }
        elseif ($action -eq 1) {
            $settings[$target.MapName].Remove($target.Name)
        }
        else {
            $value = $settings[$target.MapName][$target.Name]
            $settings[$target.MapName].Remove($target.Name)
            $settings[$toggleMapName][$target.Name] = $value
        }
    }

    while ($true) {
        if ($InitialEditTarget) {
            & $manageConfiguredSetting $InitialEditTarget
            $InitialEditTarget = $null
            continue
        }

        $configuredItems = @(Get-SetupConfigurationSettingMenuItems -Settings $settings)
        $configuredRows = @($configuredItems | ForEach-Object { "  $($_.Label)" })
        $rows = @($configuredRows + @('Add setting', 'Done'))
        $selection = Select-FromMenu -Title 'Manage organization and Power Platform settings' -Items $rows -PromptGuidanceLines @(
            'Settings apply before deployment unless their postDeploy map is selected.',
            'Use $(ENV_VAR) inside a value to resolve it per environment.',
            'The environment variable must exist at deployment time; an existing empty value is allowed.'
        ) -PromptGuidanceDocRelativePath $HelpDocRelativePath -PromptGuidanceRef $HelpRef
        if ($null -eq $selection) { return $settings }

        if ($selection -lt $configuredItems.Count) {
            & $manageConfiguredSetting $configuredItems[$selection].Target
            continue
        }

        $selection -= $configuredItems.Count
        if ($selection -eq 1) { return $settings }

        if ($selection -eq 0) {
            $available = @($catalog | Where-Object {
                    -not $settings[$_.Type].Contains($_.Name)
                })
            if ($available.Count -eq 0) {
                Write-Host 'All catalog settings are already configured.' -ForegroundColor Yellow
                continue
            }
            $propertyItems = @($available | ForEach-Object { "$($_.Type): $($_.Name) [$($_.ValueType)] - $($_.Description)" })
            $propertySelection = Select-FromMenu -Title 'Select a setting to add' -Items $propertyItems -PromptGuidanceLines @(
                'Type to search the combined organization, OrgDbOrgSettings and Power Platform catalog.'
            ) -PromptGuidanceDocRelativePath $HelpDocRelativePath -PromptGuidanceRef $HelpRef
            if ($null -eq $propertySelection) { continue }
            $entry = $available[$propertySelection]
            $phaseSelection = Select-FromMenu -Title "When should '$($entry.Name)' be applied?" -Items @(
                'Before deployment'
                'After post-deployment hook'
            ) -PromptGuidanceLines @(
                'Use before deployment for prerequisites and normal environment configuration.',
                'Use after post-deployment hook when the setting must win over hook changes.'
            ) -PromptGuidanceDocRelativePath $HelpDocRelativePath -PromptGuidanceRef $HelpRef
            if ($null -eq $phaseSelection) { continue }
            $mapName = if ($phaseSelection -eq 0) { $entry.Type } else { "postDeploy$($entry.Type.Substring(0, 1).ToUpperInvariant())$($entry.Type.Substring(1))" }
            $defaultMap = $devMetadata.($entry.Type)
            $devValue = @($defaultMap.Keys | Where-Object { $_ -ieq $entry.Name } | Select-Object -First 1)
            $defaultValue = if ($devValue.Count -gt 0) { [string]$defaultMap[$devValue[0]] } else { '' }
            $value = & $readTextCommand `
                -Prompt "$($entry.Name) value" `
                -DefaultValue $defaultValue `
                -PromptGuidanceLines (Get-SetupConfigurationSettingValueGuidance -ValueType $entry.ValueType) `
                -AllowEmpty
            $settings[$mapName][$entry.Name] = $value
            continue
        }
    }
}
