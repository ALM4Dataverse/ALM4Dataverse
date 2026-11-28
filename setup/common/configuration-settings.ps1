function Get-SetupConfigurationSettingCatalog {
    <#
    .SYNOPSIS
        Returns the shared catalog of deployable organization and Power Platform settings.
    .DESCRIPTION
        The catalog combines public Dataverse/Power Platform setting names with
        descriptions. The DEV value is supplied by the editor when available; catalog
        entries remain selectable when metadata discovery is unavailable.
    #>
    [CmdletBinding()]
    param()

    @(
        [pscustomobject]@{ Type = 'organizationSettings'; Name = 'iscustomcontrolsincanvasappsenabled'; Description = 'Enables custom controls in canvas apps.' }
        [pscustomobject]@{ Type = 'organizationSettings'; Name = 'isemailmonitoringallowed'; Description = 'Allows email monitoring for the organization.' }
        [pscustomobject]@{ Type = 'organizationSettings'; Name = 'maxrecordsforretrieval'; Description = 'Maximum records returned by a retrieval operation.' }
        [pscustomobject]@{ Type = 'orgDbOrgSettings'; Name = 'IsLockDownOfUnmanagedCustomizationEnabled'; Description = 'Controls whether unmanaged customization is locked down.' }
        [pscustomobject]@{ Type = 'orgDbOrgSettings'; Name = 'MaxChildBatchSize'; Description = 'Maximum number of child requests in a batch.' }
        [pscustomobject]@{ Type = 'powerPlatformSettings'; Name = 'PowerApps_AllowCodeApps'; Description = 'Controls whether code apps are allowed in the environment.' }
        [pscustomobject]@{ Type = 'powerPlatformSettings'; Name = 'PowerApps_EnableMakerOnboarding'; Description = 'Controls maker onboarding for the environment.' }
        [pscustomobject]@{ Type = 'powerPlatformSettings'; Name = 'PowerPlatformGovernance_EnableManagedEnvironments'; Description = 'Controls managed-environment governance.' }
    )
}

function Get-SetupConfigurationSettingMaps {
    [CmdletBinding()]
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
    [CmdletBinding()]
    param([Parameter()][AllowNull()][System.Collections.IDictionary]$Settings)

    $count = 0
    foreach ($map in @($Settings.Values)) { $count += @($map.Keys).Count }
    if ($count -eq 0) { return 'No organization or Power Platform settings configured' }
    return "$count organization/Power Platform setting(s) configured"
}

function Get-SetupConfigurationSettingDevDefaults {
    [CmdletBinding()]
    param(
        [Parameter()][string]$EnvironmentUrl,
        [Parameter()][string]$TenantId
    )

    $defaults = @{}
    if ([string]::IsNullOrWhiteSpace($EnvironmentUrl) -or $null -eq (Get-Command Get-DataverseConnection -ErrorAction SilentlyContinue)) {
        return $defaults
    }

    try {
        $tokenCallback = Get-SetupAccessTokenCallback -ResourceUrl $EnvironmentUrl -TenantId $TenantId
        $connection = Get-DataverseConnection -Url $EnvironmentUrl -AccessToken $tokenCallback
        $organization = Get-DataverseRecord -Connection $connection -TableName 'organization' -Columns '*' | Select-Object -First 1
        foreach ($property in @($organization.PSObject.Properties)) {
            $defaults[[string]$property.Name] = $property.Value
        }
    }
    catch {
        Write-Host "Could not read DEV organization settings from '$EnvironmentUrl': $($_.Exception.Message)" -ForegroundColor Yellow
    }
    return $defaults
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
        [Parameter()][string]$HelpRef
    )

    $settings = Get-SetupConfigurationSettingMaps -Configuration $InitialSettings
    $catalog = @(Get-SetupConfigurationSettingCatalog)
    $devDefaults = Get-SetupConfigurationSettingDevDefaults -EnvironmentUrl $DevEnvironmentUrl -TenantId $TenantId
    $readTextCommand = Get-SetupCommandBinding -Name Read-TextWithDefault
    while ($true) {
        $rows = @('Add setting', 'Edit setting', 'Remove setting', 'Done')
        $selection = Select-FromMenu -Title 'Manage organization and Power Platform settings' -Items $rows -PromptGuidanceLines @(
            'Settings apply before deployment unless their postDeploy map is selected.',
            'The default is read from the DEV environment when available, then can be edited.',
            'Use $(ENV_VAR) inside a value to resolve it per environment.',
            'The environment variable must exist at deployment time; an existing empty value is allowed.'
        ) -PromptGuidanceDocRelativePath $HelpDocRelativePath -PromptGuidanceRef $HelpRef
        if ($null -eq $selection -or $selection -eq 3) { return $settings }

        if ($selection -eq 0) {
            $available = @($catalog | Where-Object {
                    -not $settings[$_.Type].Contains($_.Name)
                })
            if ($available.Count -eq 0) {
                Write-Host 'All catalog settings are already configured.' -ForegroundColor Yellow
                continue
            }
            $propertyItems = @($available | ForEach-Object { "$($_.Type): $($_.Name) - $($_.Description)" })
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
            $devValue = @($devDefaults.Keys | Where-Object { $_ -ieq $entry.Name } | Select-Object -First 1)
            $defaultValue = if ($devValue.Count -gt 0) { [string]$devDefaults[$devValue[0]] } else { '' }
            $value = & $readTextCommand -Prompt "$($entry.Name) value" -DefaultValue $defaultValue
            $settings[$mapName][$entry.Name] = $value
            continue
        }

        $configured = @(
            foreach ($mapName in $settings.Keys) {
                foreach ($name in $settings[$mapName].Keys) {
                    "${mapName}: $name"
                }
            }
        )
        if ($configured.Count -eq 0) {
            Write-Host 'No settings are configured yet.' -ForegroundColor Yellow
            continue
        }
        $configuredSelection = Select-FromMenu -Title $(if ($selection -eq 1) { 'Select a setting to edit' } else { 'Select a setting to remove' }) -Items $configured -PromptGuidanceLines @(
            'Settings from all supported types are shown together.'
        ) -PromptGuidanceDocRelativePath $HelpDocRelativePath -PromptGuidanceRef $HelpRef
        if ($null -eq $configuredSelection) { continue }
        $parts = $configured[$configuredSelection] -split ': ', 2
        $mapName = $parts[0]
        $name = $parts[1]
        if ($selection -eq 2) {
            $settings[$mapName].Remove($name)
        }
        else {
            $value = & $readTextCommand -Prompt "$name value" -DefaultValue ([string]$settings[$mapName][$name])
            $settings[$mapName][$name] = $value
        }
    }
}
