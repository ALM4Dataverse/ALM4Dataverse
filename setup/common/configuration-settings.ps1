# The community OrgDbOrgSettings XML retains settings that current platform versions
# reject, and an environment can still contain them from earlier overrides or tools.
# Exclude these names from maintained and runtime catalog entries; re-validate the
# list when the community catalog or target platform version changes.
$script:SetupUnsupportedOrgDbOrgSettings = @(
    'AuditRetentionPeriod'
    'ClearSystemUserPrincipalsWhenDisable'
    'SolutionExportExtendedTimeout'
    'TDSListenerInitialized'
    'TotalRecordThreshholdSwitchToMultiplelineTVF'
    'VisibleRecordThreshholdSwitchToMultiplelineTVF'
)

function Merge-SetupConfigurationSettingCatalog {
    <#
    .SYNOPSIS
        Merges catalog entries and removes case-insensitive type/name duplicates.
    .DESCRIPTION
        Earlier entries win, so a maintained entry with a description and value type
        keeps its metadata when a runtime entry describes the same setting.
    #>
    [CmdletBinding()]
    [OutputType([System.Array])]
    [OutputType([object[]])]
    param(
        [Parameter()][AllowNull()][object[]]$Catalog,
        [Parameter()][AllowNull()][object[]]$Additional
    )

    $byKey = [ordered]@{}
    foreach ($entry in @($Catalog) + @($Additional)) {
        if ($null -eq $entry) { continue }
        $key = "$($entry.Type)|$($entry.Name)".ToLowerInvariant()
        if (-not $byKey.Contains($key)) {
            $byKey[$key] = $entry
        }
    }
    return @($byKey.Values)
}

function Get-SetupConfigurationSettingCatalog {
    <#
    .SYNOPSIS
        Returns the maintained catalog of organization table and OrgDbOrgSettings entries.
    .DESCRIPTION
        Organization-table entries combine the organization attributes from the community
        OrgDbOrgSettings XML with organization-table settings the XML doesn't list.
        OrgDbOrgSettings entries combine the community XML with newer settings that were
        validated against current environments after the community list was last updated.
        Power Platform settings are discovered from the connected DEV environment instead
        of being maintained as a potentially stale list.
    #>
    [CmdletBinding()]
    [OutputType([System.Array])]
    [OutputType([object[]])]
    param()

    $entries = @(
        # Organization-table columns not covered by the community XML. Names are the
        # lowercase logical names the settings cmdlet resolves.
        [pscustomobject]@{ Type = 'organizationSettings'; Name = 'iscustomcontrolsincanvasappsenabled'; ValueType = 'Boolean'; DefaultValue = $null; Description = 'Enables custom controls in canvas apps.' }
        [pscustomobject]@{ Type = 'organizationSettings'; Name = 'isemailmonitoringallowed'; ValueType = 'Boolean'; DefaultValue = $null; Description = 'Allows email monitoring for the organization when Email Engagement is available.' }
        [pscustomobject]@{ Type = 'organizationSettings'; Name = 'maxuploadfilesize'; ValueType = 'Integer'; DefaultValue = $null; Description = 'Maximum size in bytes of a file that can be uploaded.' }

        # OrgDbOrgSettings introduced after the community XML was last updated. Keep
        # these in sync with the current environment when validating the catalog.
        [pscustomobject]@{ Type = 'orgDbOrgSettings'; Name = 'AllowAccessToTDSEndpoint'; ValueType = 'Boolean'; DefaultValue = $null; Description = 'Allows user-level access control for the TDS endpoint. Enable the TDS endpoint first.' }
        [pscustomobject]@{ Type = 'orgDbOrgSettings'; Name = 'BlockDeleteManagedAttributeMap'; ValueType = 'Boolean'; DefaultValue = $null; Description = 'Blocks deletion of out-of-the-box attribute maps.' }
        [pscustomobject]@{ Type = 'orgDbOrgSettings'; Name = 'CreateOnlyNonEmptyAddressRecordsForEligibleEntities'; ValueType = 'Boolean'; DefaultValue = $null; Description = 'Stops creating empty address records for accounts, contacts and leads.' }
        [pscustomobject]@{ Type = 'orgDbOrgSettings'; Name = 'EnableDeleteAddressRecords'; ValueType = 'Boolean'; DefaultValue = $null; Description = 'Enables deletion of address records.' }
        [pscustomobject]@{ Type = 'orgDbOrgSettings'; Name = 'EnableSecurityOnAttachment'; ValueType = 'Boolean'; DefaultValue = $null; Description = 'Enables security on the attachment entity.' }
        [pscustomobject]@{ Type = 'orgDbOrgSettings'; Name = 'EnableSystemUserDelete'; ValueType = 'Boolean'; DefaultValue = $null; Description = 'Enables deletion of disabled users.' }
        [pscustomobject]@{ Type = 'orgDbOrgSettings'; Name = 'EnableWorkIQ'; ValueType = 'Boolean'; DefaultValue = $null; Description = 'Turns on Dataverse intelligence for agents.' }
        [pscustomobject]@{ Type = 'orgDbOrgSettings'; Name = 'IsDVCopilotForTextDataEnabled'; ValueType = 'Boolean'; DefaultValue = $null; Description = 'Enables Dataverse Copilot features for text data.' }
        [pscustomobject]@{ Type = 'orgDbOrgSettings'; Name = 'IsExcelToExistingTableWithAssistedMappingEnabled'; ValueType = 'Boolean'; DefaultValue = $null; Description = 'Enables AI-assisted mapping when importing Excel data into an existing table.' }
        [pscustomobject]@{ Type = 'orgDbOrgSettings'; Name = 'IsFabricVirtualTableEnabled'; ValueType = 'Boolean'; DefaultValue = $null; Description = 'Enables Dataverse virtual tables backed by Fabric OneLake data.' }
        [pscustomobject]@{ Type = 'orgDbOrgSettings'; Name = 'IsLinkToFabricEnabled'; ValueType = 'Boolean'; DefaultValue = $null; Description = 'Links Dataverse tables with a Microsoft Fabric workspace.' }
        [pscustomobject]@{ Type = 'orgDbOrgSettings'; Name = 'IsLockdownOfUnmanagedCustomizationEnabled'; ValueType = 'Boolean'; DefaultValue = $null; Description = 'Blocks unmanaged customizations in the environment.' }
        [pscustomobject]@{ Type = 'orgDbOrgSettings'; Name = 'IsMCPEnabled'; ValueType = 'Boolean'; DefaultValue = $null; Description = 'Allows MCP clients to interact with the Dataverse MCP server.' }
        [pscustomobject]@{ Type = 'orgDbOrgSettings'; Name = 'IsMCPPreviewEnabled'; ValueType = 'Boolean'; DefaultValue = $null; Description = 'Enables non-Copilot Studio MCP clients for the Dataverse MCP server.' }
        [pscustomobject]@{ Type = 'orgDbOrgSettings'; Name = 'IsRetentionEnabled'; ValueType = 'Boolean'; DefaultValue = $null; Description = 'Enables retention policies for the environment.' }
        [pscustomobject]@{ Type = 'orgDbOrgSettings'; Name = 'IsShadowLakeEnabled'; ValueType = 'Boolean'; DefaultValue = $null; Description = 'Enables Shadow Lake integration for the environment.' }
        [pscustomobject]@{ Type = 'orgDbOrgSettings'; Name = 'SearchAndCopilotIndexMode'; ValueType = 'Integer'; DefaultValue = $null; Description = 'Controls Dataverse search and Copilot indexing: 0 search off/Copilot on, 1 both on, 2 both off, 3 search on/Copilot off.' }
        [pscustomobject]@{ Type = 'orgDbOrgSettings'; Name = 'ShowDataInM365Copilot'; ValueType = 'Boolean'; DefaultValue = $null; Description = 'Allows environment data availability in Microsoft 365 Copilot.' }
    )

    if (-not [string]::IsNullOrWhiteSpace($script:SetupOrgDbOrgSettingsCatalogXml)) {
        $catalogXmlText = $script:SetupOrgDbOrgSettingsCatalogXml.TrimStart([char]0xfeff)
        $catalogXml = [xml]$catalogXmlText
        foreach ($setting in @($catalogXml.defaultOrgSettings.orgSetting)) {
            $valueType = switch ([string]$setting.settingType) {
                'Boolean' { 'Boolean' }
                'Number' { 'Number' }
                'Double' { 'Number' }
                'String' { 'Text' }
                default { 'Text' }
            }
            $description = [System.Net.WebUtility]::HtmlDecode((([string]$setting.description) -replace '<[^>]+>', '')).Trim()
            $isOrganizationAttribute = [string]$setting.isOrganizationAttribute -eq 'true'
            if (-not $isOrganizationAttribute -and [string]$setting.name -in $script:SetupUnsupportedOrgDbOrgSettings) { continue }
            $entries += [pscustomobject]@{
                # Organization attributes use the lowercase logical names the settings cmdlet resolves.
                Type         = if ($isOrganizationAttribute) { 'organizationSettings' } else { 'orgDbOrgSettings' }
                Name         = if ($isOrganizationAttribute) { ([string]$setting.name).ToLowerInvariant() } else { [string]$setting.name }
                ValueType    = $valueType
                DefaultValue = [string]$setting.defaultValue
                Description  = $description
            }
        }
    }

    return @(Merge-SetupConfigurationSettingCatalog -Catalog $entries | Sort-Object Type, Name)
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
            if ($Type -eq 'orgDbOrgSettings' -and [string]$property.Name -in $script:SetupUnsupportedOrgDbOrgSettings) { continue }
            [pscustomobject]@{
                Type         = $Type
                Name         = [string]$property.Name
                ValueType    = Get-SetupConfigurationSettingValueType -Value $property.Value
                DefaultValue = if ($null -eq $property.Value) { $null } else { [string]$property.Value }
                Description  = "Discovered from the DEV environment's $Type metadata."
            }
        }
    )
}

function Get-SetupConfigurationSettingOrganizationEntries {
    <#
    .SYNOPSIS
        Returns runtime organization-table catalog entries for writable columns.
    .DESCRIPTION
        Filters organization attribute metadata to simple, updatable columns so every
        runtime entry can be applied by the settings cmdlet. Display and schema names
        are used for guidance, and the DEV value becomes the suggested default.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Returns runtime catalog entries for organization settings.')]
    [CmdletBinding()]
    [OutputType([System.Array])]
    [OutputType([object[]])]
    param(
        [Parameter()][AllowNull()][object[]]$AttributeMetadata,
        [Parameter()][AllowNull()][object]$Values
    )

    if ($null -eq $AttributeMetadata -or @($AttributeMetadata).Count -eq 0) { return @() }

    $valueMap = @{}
    if ($null -ne $Values) {
        foreach ($property in @($Values.PSObject.Properties)) {
            $valueMap[([string]$property.Name).ToLowerInvariant()] = $property.Value
        }
    }

    @(
        foreach ($attribute in @($AttributeMetadata)) {
            if ($attribute.IsValidForUpdate -ne $true) { continue }
            if ($attribute.IsPrimaryId -eq $true) { continue }
            if ($attribute.IsLogical -eq $true) { continue }

            $valueType = switch ([string]$attribute.AttributeType) {
                'Boolean' { 'Boolean'; break }
                'Integer' { 'Integer'; break }
                'BigInt' { 'Integer'; break }
                'Picklist' { 'Integer'; break }
                'Decimal' { 'Number'; break }
                'Double' { 'Number'; break }
                'Money' { 'Number'; break }
                'String' { 'Text'; break }
                'Memo' { 'Text'; break }
                default { $null }
            }
            if ($null -eq $valueType) { continue }

            $name = ([string]$attribute.LogicalName).ToLowerInvariant()
            $description = [string]$attribute.Description.UserLocalizedLabel.Label
            if ([string]::IsNullOrWhiteSpace($description)) {
                $description = [string]$attribute.DisplayName.UserLocalizedLabel.Label
            }
            if ([string]::IsNullOrWhiteSpace($description)) {
                $description = "Organization-table column '$name'."
            }

            [pscustomobject]@{
                Type         = 'organizationSettings'
                Name         = $name
                ValueType    = $valueType
                DefaultValue = if ($valueMap.ContainsKey($name) -and $null -ne $valueMap[$name]) { [string]$valueMap[$name] } else { $null }
                Description  = $description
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
    if ($null -ne $Configuration -and $Configuration.Contains('environmentValueSources')) {
        $maps['environmentValueSources'] = Get-SetupEnvironmentValueSources -Configuration $Configuration
    }
    return $maps
}

function Get-SetupConfigurationSettingsSummary {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Summarizes the collection of configuration setting maps.')]
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter()][AllowNull()][System.Collections.IDictionary]$Settings)

    $count = 0
    foreach ($mapName in @('organizationSettings', 'orgDbOrgSettings', 'powerPlatformSettings',
            'postDeployOrganizationSettings', 'postDeployOrgDbOrgSettings', 'postDeployPowerPlatformSettings')) {
        if ($null -ne $Settings -and $Settings.Contains($mapName)) { $count += @($Settings[$mapName].Keys).Count }
    }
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
    $formatCommand = Get-SetupCommandBinding -Name Format-AlmSetupPowerShellDataValue
    foreach ($mapName in @('organizationSettings', 'orgDbOrgSettings', 'powerPlatformSettings',
            'postDeployOrganizationSettings', 'postDeployOrgDbOrgSettings', 'postDeployPowerPlatformSettings')) {
        if ($null -eq $Settings -or -not $Settings.Contains($mapName)) { continue }
        foreach ($name in $Settings[$mapName].Keys) {
            $value = & $formatCommand -Value $Settings[$mapName][$name]
            $menuItems += [pscustomobject]@{
                Label  = "$mapName`: $name = $value"
                Depth  = 1
                Icon   = 'settings'
                Target = [pscustomobject]@{
                    Kind    = 'ConfigurationSetting'
                    MapName = [string]$mapName
                    Name    = [string]$name
                }
            }
        }
    }
    $menuItems += [pscustomobject]@{
        Label  = 'Add setting'
        Depth  = 1
        Icon   = 'plus'
        Target = [pscustomobject]@{
            Kind = 'AddConfigurationSetting'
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
        'Add a Liquid filter for transforms, for example $(LINK | url_encode) or $(OPTIONAL | default: ''fallback'').'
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

    $runtimeEntries = @()
    try {
        $tokenCallback = Get-SetupAccessTokenCallback -ResourceUrl $EnvironmentUrl -TenantId $TenantId
        $connection = Get-DataverseConnection -Url $EnvironmentUrl -AccessToken $tokenCallback

        $organization = $null
        $organizationAttributes = @()
        try {
            $organization = Get-DataverseOrganizationSettings -Connection $connection
            foreach ($property in @($organization.PSObject.Properties)) {
                if ($property.Name -in @('Id', 'TableName')) { continue }
                $defaults.organizationSettings[[string]$property.Name] = $property.Value
            }
        }
        catch {
            Write-Host "Could not read DEV organization settings from '$EnvironmentUrl': $($_.Exception.Message)" -ForegroundColor Yellow
        }
        try {
            $organizationAttributes = @(Get-DataverseAttributeMetadata -Connection $connection -EntityName 'organization' -UseMetadataCache)
        }
        catch {
            Write-Host "Could not read DEV organization metadata from '$EnvironmentUrl': $($_.Exception.Message)" -ForegroundColor Yellow
        }
        $runtimeEntries += @(Get-SetupConfigurationSettingOrganizationEntries -AttributeMetadata $organizationAttributes -Values $organization)

        $orgDbSettings = [pscustomobject]@{}
        try {
            $orgDbSettings = Get-DataverseOrganizationSettings -Connection $connection -OrgDbOrgSettings
            foreach ($property in @($orgDbSettings.PSObject.Properties)) {
                $defaults.orgDbOrgSettings[[string]$property.Name] = $property.Value
            }
            $runtimeEntries += @(Get-SetupConfigurationSettingRuntimeEntries -Value $orgDbSettings -Type orgDbOrgSettings)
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

            $cloud = Get-SetupCloudConfiguration
            $powerPlatformTokenCallback = Get-SetupAccessTokenCallback `
                -ResourceUrl $cloud.PowerPlatformApiUrl `
                -TenantId $TenantId
            $powerPlatformToken = & $powerPlatformTokenCallback $cloud.PowerPlatformApiUrl
            $encodedFilter = [System.Uri]::EscapeDataString("dataverseId eq '$organizationId'")
            $environmentResponse = Invoke-RestMethod `
                -Uri "$($cloud.PowerPlatformApiUrl)/environmentmanagement/environments?%24filter=$encodedFilter&%24select=id,dataverseId&%24top=2&api-version=2024-10-01" `
                -Method Get `
                -Headers @{ Authorization = "Bearer $powerPlatformToken" } `
                -ErrorAction Stop
            $environmentId = [string](@($environmentResponse.value)[0].id)
            if ([string]::IsNullOrWhiteSpace($environmentId)) {
                throw 'The Power Platform API did not return an environment ID for the DEV organization.'
            }

            $settingsResponse = Invoke-RestMethod `
                -Uri "$($cloud.PowerPlatformApiUrl)/environmentmanagement/environments/$environmentId/settings?api-version=2024-10-01" `
                -Method Get `
                -Headers @{ Authorization = "Bearer $powerPlatformToken" } `
                -ErrorAction Stop
            $powerPlatformSettings = @($settingsResponse.objectResult)[0]
            foreach ($property in @($powerPlatformSettings.PSObject.Properties)) {
                $defaults.powerPlatformSettings[[string]$property.Name] = $property.Value
            }
            $runtimeEntries += @(Get-SetupConfigurationSettingRuntimeEntries -Value $powerPlatformSettings -Type powerPlatformSettings)
        }
        catch {
            Write-Host "Could not read DEV Power Platform settings from '$EnvironmentUrl': $($_.Exception.Message)" -ForegroundColor Yellow
        }

        $defaults.Catalog = @(Merge-SetupConfigurationSettingCatalog -Catalog $defaults.Catalog -Additional $runtimeEntries)
    }
    catch {
        Write-Host "Could not read DEV settings from '$EnvironmentUrl': $($_.Exception.Message)" -ForegroundColor Yellow
    }
    return [pscustomobject]$defaults
}

function Read-SetupConfigurationSettingDataValue {
    <#
    .SYNOPSIS
        Reads a typed PowerShell data value or scriptblock for one environment setting.
    .DESCRIPTION
        Offers the current value as a data literal in a multiline prompt. Parsing uses
        the alm-config data-file importer, so values and scriptblocks are validated
        without being executed. A parse error keeps the previous value and reports the
        problem. InitialOnly asks whether to use the data form instead of returning a
        changed value, for the add flow.
    .PARAMETER Name
        Setting name shown in the prompt.
    .PARAMETER CurrentValue
        Value to prefill; scriptblocks render with their braces.
    .PARAMETER ValueGuidance
        Type guidance shown with the prompt.
    .PARAMETER InitialOnly
        Returns a UseDataValue flag instead of a changed value.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][string]$Name,
        [Parameter()][AllowNull()][object]$CurrentValue,
        [Parameter()][string[]]$ValueGuidance = @(),
        [Parameter()][string]$HelpDocRelativePath,
        [Parameter()][string]$HelpRef,
        [Parameter()][switch]$InitialOnly
    )

    $defaultText = Format-AlmSetupPowerShellDataValue -Value $CurrentValue
    $guidance = @(
        'Enter a PowerShell data value: $true, a number, a quoted string, an array, a hashtable, or a scriptblock.'
        'The value is parsed as data and is never executed during setup.'
        'Scriptblocks receive $Context at deployment time.'
    ) + @($ValueGuidance)

    if ($InitialOnly) {
        # Plain text such as a geography or rule-set name needs no second question;
        # typed values and scriptblocks do because they change the stored type.
        if ($defaultText -notmatch '^\s*([@\$\[\{\(\-0-9'']|")') {
            return [pscustomobject]@{ UseDataValue = $false; Changed = $false; Value = $null }
        }
        $choice = Select-FromMenu `
            -Title "Store '$Name' as plain text or as a PowerShell data value?" `
            -Items @(
                'Store the text exactly as entered'
                'Store a typed value or scriptblock (for example $true or { ... })'
            ) `
            -PromptGuidanceLines $guidance `
            -PromptGuidanceDocRelativePath $HelpDocRelativePath `
            -PromptGuidanceRef $HelpRef
        if ($null -eq $choice -or $choice -eq 0) { return [pscustomobject]@{ UseDataValue = $false; Changed = $false; Value = $null } }
    }

    while ($true) {
        $text = Read-MultilineText `
            -Prompt "$Name value (PowerShell data)" `
            -DefaultValue $defaultText `
            -AllowEmpty `
            -PromptGuidanceLines $guidance `
            -PromptGuidanceDocRelativePath $HelpDocRelativePath `
            -PromptGuidanceRef $HelpRef
        if ($null -eq $text) { return [pscustomobject]@{ UseDataValue = $true; Changed = $false; Value = $null } }
        if ([string]::IsNullOrWhiteSpace($text)) {
            return [pscustomobject]@{ UseDataValue = $true; Changed = $true; Value = '' }
        }
        try {
            $parsed = ConvertFrom-AlmSetupPowerShellDataValue -Text $text.Trim()
            return [pscustomobject]@{ UseDataValue = $true; Changed = $true; Value = $parsed }
        }
        catch {
            Write-Host "The value could not be read as PowerShell data: $($_.Exception.Message)" -ForegroundColor Yellow
        }
    }
}

function Invoke-SetupConfigurationSettingsEditor {
    <#
    .SYNOPSIS
        Manages all supported organization and Power Platform setting maps in one menu.
    .DESCRIPTION
        The property picker is searchable and shows catalog metadata in guidance.
        Existing values are the DEV defaults when available; values can contain
        $(ENV_VAR) or $(ENV_VAR | filter) placeholders for per-environment values.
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
    # Preserve non-map root settings carried beside these maps, such as
    # warningSuppressions, warningErrors and sharepointpnp, so editing this step cannot drop them.
    if ($null -ne $InitialSettings) {
        foreach ($key in $InitialSettings.Keys) {
            if (-not $settings.Contains([string]$key)) {
                $settings[[string]$key] = $InitialSettings[$key]
            }
        }
    }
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
        $currentDisplay = Format-AlmSetupPowerShellDataValue -Value $settings[$target.MapName][$target.Name]
        $settingLabel = [string]$target.Name
        $action = Select-FromMenu `
            -Title "Manage setting: $($target.MapName): $($target.Name) = $currentDisplay" `
            -Items @("$($settingLabel): $currentDisplay", 'Edit as a PowerShell data value or scriptblock', 'Remove setting', $toggleLabel, 'Cancel') `
            -MenuSections @(
                [pscustomobject]@{
                    Title = 'Setting'
                    StartIndex = 0
                    ItemCount = 1
                    IsAction = $false
                    Layout = 'Form'
                    Columns = @('Name', 'Value')
                    Rows = @([pscustomobject]@{ Cells = @($settingLabel, $currentDisplay) })
                }
                [pscustomobject]@{ Title = 'More options'; StartIndex = 1; ItemCount = 4; IsAction = $true }
            ) `
            -PromptGuidanceLines @(
                'Edit keeps the setting in the selected deployment phase.',
                'Scriptblocks and typed literals are parsed as data and are never run by setup.',
                'Remove deletes the setting from the configuration.'
            ) `
            -PromptGuidanceDocRelativePath $HelpDocRelativePath `
            -PromptGuidanceRef $HelpRef
        if ($null -eq $action -or $action -eq 4) {
            return
        }

        if ($action -eq 0) {
            $value = & $readTextCommand `
                -Prompt "$($target.Name) value" `
                -DefaultValue $currentDisplay `
                -PromptGuidanceLines $valueGuidance `
                -AllowEmpty
            $settings[$target.MapName][$target.Name] = $value
        }
        elseif ($action -eq 1) {
            $parsed = Read-SetupConfigurationSettingDataValue `
                -Name $target.Name `
                -CurrentValue $settings[$target.MapName][$target.Name] `
                -ValueGuidance $valueGuidance `
                -HelpDocRelativePath $HelpDocRelativePath `
                -HelpRef $HelpRef
            if ($parsed.Changed) {
                $settings[$target.MapName][$target.Name] = $parsed.Value
            }
        }
        elseif ($action -eq 2) {
            $settings[$target.MapName].Remove($target.Name)
        }
        else {
            $value = $settings[$target.MapName][$target.Name]
            $settings[$target.MapName].Remove($target.Name)
            $settings[$toggleMapName][$target.Name] = $value
        }
    }
    $addConfiguredSetting = {
        $available = @($catalog | Where-Object {
                $postDeployMapName = "postDeploy$($_.Type.Substring(0, 1).ToUpperInvariant())$($_.Type.Substring(1))"
                -not ($settings[$_.Type].Contains($_.Name) -or $settings[$postDeployMapName].Contains($_.Name))
            })
        if ($available.Count -eq 0) {
            Write-Host 'All catalog settings are already configured.' -ForegroundColor Yellow
            return
        }
        $propertyItems = @($available | ForEach-Object { "$($_.Type): $($_.Name) [$($_.ValueType)] - $($_.Description)" })
        $propertySelection = Select-FromMenu -Title 'Select a setting to add' -Items $propertyItems -PromptGuidanceLines @(
            'Type to search the combined organization, OrgDbOrgSettings and Power Platform catalog.'
        ) -PromptGuidanceDocRelativePath $HelpDocRelativePath -PromptGuidanceRef $HelpRef
        if ($null -eq $propertySelection) { return }
        $entry = $available[$propertySelection]
        $phaseSelection = Select-FromMenu -Title "When should '$($entry.Name)' be applied?" -Items @(
            'Before deployment'
            'After post-deployment hook'
        ) -PromptGuidanceLines @(
            'Use before deployment for prerequisites and normal environment configuration.',
            'Use after post-deployment hook when the setting must win over hook changes.'
        ) -PromptGuidanceDocRelativePath $HelpDocRelativePath -PromptGuidanceRef $HelpRef
        if ($null -eq $phaseSelection) { return }
        $mapName = if ($phaseSelection -eq 0) { $entry.Type } else { "postDeploy$($entry.Type.Substring(0, 1).ToUpperInvariant())$($entry.Type.Substring(1))" }
        $defaultMap = $devMetadata.($entry.Type)
        $devValue = @($defaultMap.Keys | Where-Object { $_ -ieq $entry.Name } | Select-Object -First 1)
        $defaultValue = if ($devValue.Count -gt 0) {
            [string]$defaultMap[$devValue[0]]
        }
        elseif ($null -ne $entry.DefaultValue) {
            [string]$entry.DefaultValue
        }
        else {
            ''
        }
        $valueGuidanceForEntry = Get-SetupConfigurationSettingValueGuidance -ValueType $entry.ValueType
        $value = & $readTextCommand `
            -Prompt "$($entry.Name) value" `
            -DefaultValue $defaultValue `
            -PromptGuidanceLines $valueGuidanceForEntry `
            -AllowEmpty
        $dataValue = Read-SetupConfigurationSettingDataValue `
            -Name $entry.Name `
            -CurrentValue $(if ([string]::IsNullOrWhiteSpace([string]$value)) { $defaultValue } else { $value }) `
            -ValueGuidance $valueGuidanceForEntry `
            -InitialOnly `
            -HelpDocRelativePath $HelpDocRelativePath `
            -HelpRef $HelpRef
        if ($dataValue.UseDataValue -and $dataValue.Changed) {
            $settings[$mapName][$entry.Name] = $dataValue.Value
        }
        else {
            $settings[$mapName][$entry.Name] = $value
        }
    }

    while ($true) {
        if ($InitialEditTarget) {
            if ([string](Get-OptionalObjectPropertyValue -InputObject $InitialEditTarget -PropertyName 'Kind') -eq 'AddConfigurationSetting') {
                & $addConfiguredSetting
            }
            else {
                & $manageConfiguredSetting $InitialEditTarget
            }
            return $settings
        }

        $configuredItems = @(Get-SetupConfigurationSettingMenuItems -Settings $settings |
                Where-Object { $_.Target.Kind -eq 'ConfigurationSetting' })
        $configuredRows = @($configuredItems | ForEach-Object { "  $($_.Label)" })
        $rows = @($configuredRows + @('Add setting', 'Done'))
        $selection = Select-FromMenu -Title 'Manage organization and Power Platform settings' -Items $rows -PromptGuidanceLines @(
            'Settings apply before deployment unless their postDeploy map is selected.',
            'Use $(ENV_VAR) inside a value to resolve it per environment.',
            'Add a Liquid filter for transforms, for example $(LINK | url_encode).',
            'The environment variable must exist at deployment time; an existing empty value is allowed unless a default filter is used.'
        ) -PromptGuidanceDocRelativePath $HelpDocRelativePath -PromptGuidanceRef $HelpRef
        if ($null -eq $selection) { return $settings }

        if ($selection -lt $configuredItems.Count) {
            & $manageConfiguredSetting $configuredItems[$selection].Target
            continue
        }

        $selection -= $configuredItems.Count
        if ($selection -eq 1) { return $settings }

        if ($selection -eq 0) {
            & $addConfiguredSetting
            continue
        }
    }
}
