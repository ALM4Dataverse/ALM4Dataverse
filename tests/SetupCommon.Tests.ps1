BeforeAll {
    $repoRoot = Split-Path $PSScriptRoot -Parent
    . (Join-Path $repoRoot 'pipelines/scripts/common.ps1')
    . (Join-Path $repoRoot 'setup/setup-common.ps1')
    . (Join-Path $repoRoot 'setup/common/configuration-settings.ps1')
    . (Join-Path $repoRoot 'setup/common/module-configuration.ps1')
    # CI does not install the Dataverse module; provide fail-closed commands
    # so Pester can mock connections and record reads without a live environment.
    function Get-DataverseConnection {
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'Url', Justification = 'Pester mock command parameter.')]
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'AccessToken', Justification = 'Pester mock command parameter.')]
        [CmdletBinding()]
        param($Url, $AccessToken)
        throw 'Unexpected live connection.'
    }
    function Get-DataverseRecord {
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'Connection', Justification = 'Pester mock command signature.')]
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'TableName', Justification = 'Pester mock command signature.')]
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'FilterValues', Justification = 'Pester mock command signature.')]
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'Columns', Justification = 'Pester mock command signature.')]
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'FetchXml', Justification = 'Pester mock command signature.')]
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'Top', Justification = 'Pester mock command signature.')]
        [CmdletBinding()]
        param($Connection, $TableName, $FilterValues, $Columns, $FetchXml, $Top)
        throw 'Unexpected live Dataverse record query.'
    }

    function Get-DataverseAttributeMetadata {
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Matches the Dataverse module command mocked by these tests.')]
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'Connection', Justification = 'Pester mock command parameter.')]
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'EntityName', Justification = 'Pester mock command parameter.')]
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'UseMetadataCache', Justification = 'Pester mock command parameter.')]
        [CmdletBinding()]
        param($Connection, $EntityName, [switch]$UseMetadataCache)
        throw 'Unexpected live organization metadata read.'
    }
    function Get-DataverseOrganizationSettings {
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Matches the Dataverse module command mocked by these tests.')]
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'Connection', Justification = 'Pester mock command parameter.')]
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'OrgDbOrgSettings', Justification = 'Pester mock command parameter.')]
        [CmdletBinding()]
        param($Connection, [switch]$OrgDbOrgSettings)
        throw 'Unexpected live OrgDbOrgSettings read.'
    }
    function Get-DataverseWhoAmI {
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'Connection', Justification = 'Pester mock command parameter.')]
        [CmdletBinding()]
        param($Connection)
        throw 'Unexpected live WhoAmI read.'
    }
    $script:originalDisplay = $env:DISPLAY
    $script:originalWaylandDisplay = $env:WAYLAND_DISPLAY
    if (-not ('Alm4DataverseSetupAccessTokenTestRunner' -as [type])) {
        Add-Type -TypeDefinition @'
using System.Collections.ObjectModel;
using System.Management.Automation;
using System.Threading.Tasks;

public static class Alm4DataverseSetupAccessTokenTestRunner
{
    public static Task<Collection<PSObject>> Invoke(ScriptBlock callback, string resource)
    {
        return Task.Run(() => callback.Invoke(resource));
    }
}
'@
    }
}

Describe 'Infrastructure module setup configuration' {
    It 'reads and validates module declarations without resolving environment variables' {
        $configuration = Get-SetupModuleConfiguration -Config @{
            modules = @(
                @{
                    type = 'terraform'
                    path = 'infrastructure/main.tf'
                    scope = @{ type = 'subscription'; subscriptionId = 'sub'; location = 'westeurope' }
                    parameters = @{ subscription_id = 'AZURE_SUBSCRIPTION_ID' }
                }
            )
        }

        $configuration.Modules.Count | Should -Be 1
        @(Get-SetupModuleConfigurationIssue -Configuration $configuration) | Should -BeNullOrEmpty
    }

    It 'writes modules while preserving unrelated configuration' {
        $configPath = Join-Path $TestDrive 'alm-config.psd1'
        Set-Content -LiteralPath $configPath -Value "@{`n    modules = @()`n    provider = 'GitHub'`n}"
        $configuration = [pscustomobject]@{
            Modules = @([ordered]@{ type = 'bicep'; path = 'infra/main.bicep'; scope = @{ type = 'resourceGroup'; subscriptionId = 'sub'; resourceGroup = 'rg' }; parameters = @{ location = 'AZURE_LOCATION' } })
            ShapeError = ''
        }

        Set-AlmConfigModulesInFile -ConfigPath $configPath -Configuration $configuration | Should -BeTrue
        $written = Import-PowerShellDataFile -LiteralPath $configPath
        $written.provider | Should -Be 'GitHub'
        $written.modules[0].parameters.location | Should -Be 'AZURE_LOCATION'
    }

    It 'summarizes invalid modules as needing review instead of blocking the editor' {
        $wizardState = [pscustomobject]@{
            Modules = [pscustomobject]@{
                Modules = @([ordered]@{ type = 'bicep'; path = '' })
                ShapeError = ''
            }
            ModulesChanged = $false
        }

        $step = New-SetupModuleWizardStep -WizardState $wizardState

        & $step.Summary | Should -Be '1 module(s) configured; review needed'
    }

    It 'reports source modules and reserved scope parameters as invalid' {
        $configuration = Get-SetupModuleConfiguration -Config @{
            modules = @(
                @{
                    type = 'terraform'
                    source = 'contoso/network'
                    path = 'infra/main.tf'
                    scope = @{ type = 'subscription'; subscriptionId = 'sub'; location = 'westeurope' }
                    parameters = @{ alm_scope_type = 'ALM_SCOPE_TYPE' }
                }
            )
        }

        $messages = @(Get-SetupModuleConfigurationIssue -Configuration $configuration).Message
        $messages | Should -Contain 'Module 1 must use a repository path for built-in deployment; source modules are not supported.'
        $messages | Should -Contain 'Module 1 must define only one of source or path.'
        $messages | Should -Contain "Module 1 parameter 'alm_scope_type' is reserved for the deployment scope."
    }

    It 'formats source and path modules for the structured editor list' {
        Get-SetupModuleLabel -Module @{ type = 'terraform'; source = 'contoso/network' } |
            Should -Be 'terraform: contoso/network'
        Get-SetupModuleLabel -Module @{ type = 'bicep'; path = 'infra/main.bicep' } |
            Should -Be 'bicep: infra/main.bicep'
    }

    It 'lists modules and the add action without exposing removal at the top level' {
        $items = @(Get-SetupModuleMenuItem -Modules @(
                @{ type = 'bicep'; path = 'infra/main.bicep' }
            ))

        $items.Label | Should -Be @('bicep: infra/main.bicep', 'Add a module')
        $items.Target.Kind | Should -Be @('ModuleEntry', 'AddModule')
    }
}

Describe 'Configuration settings menu entries' {
    It 'handles null settings with an empty summary and add entry' {
        Get-SetupConfigurationSettingsSummary -Settings $null |
            Should -Be 'No organization or Power Platform settings configured'

        $items = @(Get-SetupConfigurationSettingMenuItems -Settings $null)
        $items | Should -HaveCount 1
        $items[0].Target.Kind | Should -Be 'AddConfigurationSetting'
    }

    It 'lists configured settings as selectable edit targets' {
        $settings = Get-SetupConfigurationSettingMaps -Configuration @{
            organizationSettings = @{ isemailmonitoringallowed = '$ORG_EMAIL_MONITORING' }
            postDeployPowerPlatformSettings = @{ PowerApps_AllowCodeApps = '$true' }
        }

        $items = @(Get-SetupConfigurationSettingMenuItems -Settings $settings)

        $items.Label | Should -Be @(
            'organizationSettings: isemailmonitoringallowed = $ORG_EMAIL_MONITORING'
            'postDeployPowerPlatformSettings: PowerApps_AllowCodeApps = $true'
            'Add setting'
        )
        $items.Depth | Should -Be @(1, 1, 1)
        $items.Icon | Should -Be @('settings', 'settings', 'plus')
        $items[0].Target.MapName | Should -Be 'organizationSettings'
        $items[1].Target.Name | Should -Be 'PowerApps_AllowCodeApps'
        $items[2].Target.Kind | Should -Be 'AddConfigurationSetting'
    }

    It 'returns only the add entry when no settings are configured' {
        $items = @(Get-SetupConfigurationSettingMenuItems -Settings (Get-SetupConfigurationSettingMaps -Configuration @{}))
        $items.Count | Should -Be 1
        $items[0].Label | Should -Be 'Add setting'
        $items[0].Target.Kind | Should -Be 'AddConfigurationSetting'
    }
}

Describe 'Configuration settings runtime catalog' {
    It 'includes organization table and community OrgDbOrgSettings catalog entries' {
        @(Get-SetupConfigurationSettingCatalog | Select-Object -ExpandProperty Type | Sort-Object -Unique) |
            Should -Be @('organizationSettings', 'orgDbOrgSettings')
        (Get-SetupConfigurationSettingCatalog | Where-Object Name -eq 'ActivateAdditionalRefreshOfWorkflowConditions').Type |
            Should -Be 'orgDbOrgSettings'
    }

    It 'has complete and unique catalog metadata' {
        $catalog = @(Get-SetupConfigurationSettingCatalog)

        $catalog.Count | Should -BeGreaterThan 200
        @($catalog | Where-Object { [string]::IsNullOrWhiteSpace($_.Name) -or [string]::IsNullOrWhiteSpace($_.Description) }).Count |
            Should -Be 0
        @($catalog | Where-Object { $_.ValueType -notin @('Boolean', 'Integer', 'Number', 'Text') }).Count |
            Should -Be 0
        @($catalog | Group-Object { "$($_.Type)|$($_.Name)".ToLowerInvariant() } | Where-Object Count -gt 1).Count |
            Should -Be 0
    }

    It 'maps community organization attributes and newer OrgDbOrgSettings into the catalog' {
        $catalog = @(Get-SetupConfigurationSettingCatalog)
        $catalogXml = [xml]$script:SetupOrgDbOrgSettingsCatalogXml.TrimStart([char]0xfeff)

        foreach ($setting in @($catalogXml.defaultOrgSettings.orgSetting | Where-Object { [string]$_.isOrganizationAttribute -eq 'true' })) {
            $name = ([string]$setting.name).ToLowerInvariant()
            @($catalog | Where-Object { $_.Type -eq 'organizationSettings' -and $_.Name -eq $name }).Count |
                Should -Be 1
        }
        ($catalog | Where-Object { $_.Type -eq 'organizationSettings' -and $_.Name -eq 'maxrecordsforexporttoexcel' }).ValueType |
            Should -Be 'Number'
        ($catalog | Where-Object { $_.Type -eq 'organizationSettings' -and $_.Name -eq 'maxuploadfilesize' }).ValueType |
            Should -Be 'Integer'
        ($catalog | Where-Object Name -eq 'IsLinkToFabricEnabled').Type | Should -Be 'orgDbOrgSettings'
        ($catalog | Where-Object Name -eq 'SearchAndCopilotIndexMode').ValueType | Should -Be 'Integer'
    }

    It 'excludes settings that current environments reject' {
        $names = @(Get-SetupConfigurationSettingCatalog | Select-Object -ExpandProperty Name)

        foreach ($name in @(
                'maxrecordsforretrieval'
                'TDSListenerInitialized'
                'AuditRetentionPeriod'
                'ClearSystemUserPrincipalsWhenDisable'
                'SolutionExportExtendedTimeout'
                'TotalRecordThreshholdSwitchToMultiplelineTVF'
                'VisibleRecordThreshholdSwitchToMultiplelineTVF'
            )) {
            $names | Should -Not -Contain $name
        }
        @($names | Where-Object { $_ -ceq 'IsLockDownOfUnmanagedCustomizationEnabled' }).Count | Should -Be 0
        @($names | Where-Object { $_ -ceq 'IsLockdownOfUnmanagedCustomizationEnabled' }).Count | Should -Be 1
    }

    It 'infers value types for runtime metadata' {
        $metadata = [pscustomobject]@{
            Enabled = $true
            Count = 4
            Ratio = [decimal]'1.5'
            Name = 'example'
        }

        $entries = @(Get-SetupConfigurationSettingRuntimeEntries -Value $metadata -Type orgDbOrgSettings)

        ($entries | Where-Object Name -eq 'Enabled').ValueType | Should -Be 'Boolean'
        ($entries | Where-Object Name -eq 'Count').ValueType | Should -Be 'Integer'
        ($entries | Where-Object Name -eq 'Ratio').ValueType | Should -Be 'Number'
        ($entries | Where-Object Name -eq 'Name').ValueType | Should -Be 'Text'
        ($entries | Where-Object Name -eq 'Name').Description | Should -Match 'DEV environment'
    }

    It 'filters unsupported OrgDbOrgSettings from runtime metadata' {
        $metadata = [pscustomobject]@{
            TDSListenerInitialized = 0
            IsLinkToFabricEnabled = $true
        }

        $entries = @(Get-SetupConfigurationSettingRuntimeEntries -Value $metadata -Type orgDbOrgSettings)

        @($entries | Where-Object Name -eq 'TDSListenerInitialized').Count | Should -Be 0
        @($entries | Where-Object Name -eq 'IsLinkToFabricEnabled').Count | Should -Be 1
    }

    It 'describes only writable simple organization attributes as runtime entries' {
        $attributes = @(
            [pscustomobject]@{
                LogicalName     = 'isemailmonitoringallowed'
                AttributeType   = 'Boolean'
                IsValidForUpdate = $true
                IsPrimaryId     = $false
                IsLogical       = $false
                Description     = [pscustomobject]@{ UserLocalizedLabel = [pscustomobject]@{ Label = 'Allows email monitoring.' } }
                DisplayName     = [pscustomobject]@{ UserLocalizedLabel = [pscustomobject]@{ Label = 'Email monitoring' } }
            }
            [pscustomobject]@{ LogicalName = 'organizationid'; AttributeType = 'Uniqueidentifier'; IsValidForUpdate = $false; IsPrimaryId = $true; IsLogical = $false }
            [pscustomobject]@{ LogicalName = 'createdon'; AttributeType = 'DateTime'; IsValidForUpdate = $false; IsPrimaryId = $false; IsLogical = $false }
            [pscustomobject]@{ LogicalName = 'versionnumber'; AttributeType = 'BigInt'; IsValidForUpdate = $false; IsPrimaryId = $false; IsLogical = $false }
        )
        $values = [pscustomobject]@{ isemailmonitoringallowed = $true }

        $entries = @(Get-SetupConfigurationSettingOrganizationEntries -AttributeMetadata $attributes -Values $values)

        $entries.Count | Should -Be 1
        $entries[0].Type | Should -Be 'organizationSettings'
        $entries[0].Name | Should -Be 'isemailmonitoringallowed'
        $entries[0].ValueType | Should -Be 'Boolean'
        $entries[0].DefaultValue | Should -Be 'True'
        $entries[0].Description | Should -Be 'Allows email monitoring.'
    }

    It 'merges DEV organization, OrgDbOrgSettings and Power Platform metadata into the catalog' {
        Mock Get-SetupAccessTokenCallback { { param($resource) $null = $resource; "token" } }
        Mock Get-DataverseConnection { [pscustomobject]@{ Name = 'connection' } }
        Mock Get-DataverseOrganizationSettings {
            if ($OrgDbOrgSettings) {
                return [pscustomobject]@{ MaxChildBatchSize = 100; IsLockdownOfUnmanagedCustomizationEnabled = $false }
            }
            [pscustomobject]@{ Id = 'org-id'; TableName = 'organization'; organizationid = 'org-id'; isemailmonitoringallowed = $true }
        }
        Mock Get-DataverseAttributeMetadata {
            @(
                [pscustomobject]@{
                    LogicalName      = 'isemailmonitoringallowed'
                    AttributeType    = 'Boolean'
                    IsValidForUpdate = $true
                    IsPrimaryId      = $false
                    IsLogical        = $false
                    Description      = [pscustomobject]@{ UserLocalizedLabel = [pscustomobject]@{ Label = 'Allows email monitoring.' } }
                    DisplayName      = [pscustomobject]@{ UserLocalizedLabel = [pscustomobject]@{ Label = 'Email monitoring' } }
                }
                [pscustomobject]@{ LogicalName = 'organizationid'; AttributeType = 'Uniqueidentifier'; IsValidForUpdate = $false; IsPrimaryId = $true; IsLogical = $false }
            )
        }
        Mock Get-DataverseWhoAmI { [pscustomobject]@{ OrganizationId = 'org-id' } }
        Mock Invoke-RestMethod {
            if ($Uri -like '*environmentmanagement/environments?%24filter*') {
                return [pscustomobject]@{ value = @([pscustomobject]@{ id = 'environment-id' }) }
            }

            [pscustomobject]@{
                objectResult = @([pscustomobject]@{
                    powerApps_AllowCodeApps = $true
                    powerPages_AllowNonProdPublicSites = 'Disabled'
                })
            }
        }

        $metadata = Get-SetupConfigurationSettingDevDefaults `
            -EnvironmentUrl 'https://dev.example.test' `
            -TenantId 'tenant-id'

        $metadata.organizationSettings.isemailmonitoringallowed | Should -BeTrue
        $metadata.orgDbOrgSettings.MaxChildBatchSize | Should -Be 100
        $metadata.powerPlatformSettings.powerApps_AllowCodeApps | Should -BeTrue
        @($metadata.Catalog | Where-Object { $_.Type -eq 'organizationSettings' -and $_.Name -eq 'isemailmonitoringallowed' }).Count |
            Should -Be 1
        @($metadata.Catalog | Where-Object { $_.Name -eq 'organizationid' }).Count | Should -Be 0
        ($metadata.Catalog | Where-Object { $_.Type -eq 'orgDbOrgSettings' -and $_.Name -eq 'MaxChildBatchSize' }).ValueType |
            Should -Be 'Integer'
        ($metadata.Catalog | Where-Object { $_.Type -eq 'powerPlatformSettings' -and $_.Name -eq 'powerApps_AllowCodeApps' }).ValueType |
            Should -Be 'Boolean'
    }
}

Describe 'Setup MSAL assembly initialization' {
    It 'prefers runtime-matched Core and Broker assets and loads them as a pair' {
        $moduleBase = Join-Path $TestDrive 'runtime-matched-dataverse-module'
        if ($PSVersionTable.PSEdition -eq 'Core') {
            $runtimeMajor = [System.Environment]::Version.Major
            $targetFramework = if ($runtimeMajor -ge 10) {
                "net$runtimeMajor.0"
            }
            elseif ($runtimeMajor -eq 9) {
                'net9.0'
            }
            else {
                'net8.0'
            }
        }
        else {
            $targetFramework = 'net462'
        }

        $targetDirectory = Join-Path (Join-Path $moduleBase 'cmdlets') $targetFramework
        New-Item -ItemType Directory -Path $targetDirectory -Force | Out-Null
        $corePath = Join-Path $targetDirectory 'Microsoft.Identity.Client.dll'
        $brokerPath = Join-Path $targetDirectory 'Microsoft.Identity.Client.Broker.dll'
        Set-Content -LiteralPath $corePath -Value ''
        Set-Content -LiteralPath $brokerPath -Value ''

        if ($PSVersionTable.PSEdition -eq 'Core' -and $targetFramework -ne 'net8.0') {
            $fallbackDirectory = Join-Path (Join-Path $moduleBase 'cmdlets') 'net8.0'
            New-Item -ItemType Directory -Path $fallbackDirectory -Force | Out-Null
            Set-Content -LiteralPath (Join-Path $fallbackDirectory 'Microsoft.Identity.Client.dll') -Value ''
            Set-Content -LiteralPath (Join-Path $fallbackDirectory 'Microsoft.Identity.Client.Broker.dll') -Value ''
        }

        $paths = Get-SetupMsalAssemblyPath -ModuleBase $moduleBase
        $paths.CorePath | Should -Be $corePath
        $paths.BrokerPath | Should -Be $brokerPath

        $script:setupMsalAssemblyLoadPaths = @()
        Mock Get-SetupAssemblyVersion { [version]'4.84.1.0' }
        Mock Get-SetupDefaultContextAssembly { $null }
        Mock Add-Type { $script:setupMsalAssemblyLoadPaths += $Path }

        Initialize-SetupMsalAssembly -ModuleBase $moduleBase

        $script:setupMsalAssemblyLoadPaths | Should -Be @($corePath, $brokerPath)
    }

    It 'supports older module assets without a Broker assembly' {
        $moduleBase = Join-Path $TestDrive 'core-only-dataverse-module'
        $targetFramework = if ($PSVersionTable.PSEdition -eq 'Core') { 'net8.0' } else { 'net462' }
        $targetDirectory = Join-Path (Join-Path $moduleBase 'cmdlets') $targetFramework
        New-Item -ItemType Directory -Path $targetDirectory -Force | Out-Null
        $corePath = Join-Path $targetDirectory 'Microsoft.Identity.Client.dll'
        Set-Content -LiteralPath $corePath -Value ''

        $script:setupMsalAssemblyLoadPaths = @()
        Mock Get-SetupAssemblyVersion { [version]'4.84.1.0' }
        Mock Get-SetupDefaultContextAssembly { $null }
        Mock Add-Type { $script:setupMsalAssemblyLoadPaths += $Path }

        Initialize-SetupMsalAssembly -ModuleBase $moduleBase

        $script:setupMsalAssemblyLoadPaths | Should -Be @($corePath)
    }

    It 'rejects an incompatible MSAL assembly already loaded in the default context' {
        $moduleBase = Join-Path $TestDrive 'incompatible-dataverse-module'
        $targetFramework = if ($PSVersionTable.PSEdition -eq 'Core') { 'net8.0' } else { 'net462' }
        $targetDirectory = Join-Path (Join-Path $moduleBase 'cmdlets') $targetFramework
        New-Item -ItemType Directory -Path $targetDirectory -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $targetDirectory 'Microsoft.Identity.Client.dll') -Value ''
        Set-Content -LiteralPath (Join-Path $targetDirectory 'Microsoft.Identity.Client.Broker.dll') -Value ''

        $script:setupMismatchedMsalAssembly = [pscustomobject]@{}
        $script:setupMismatchedMsalAssembly | Add-Member -MemberType ScriptMethod -Name GetName -Value {
            [pscustomobject]@{ Version = [version]'4.83.0.0' }
        }
        Mock Get-SetupAssemblyVersion { [version]'4.84.1.0' }
        Mock Get-SetupDefaultContextAssembly {
            if ($Name -eq 'Microsoft.Identity.Client') {
                return $script:setupMismatchedMsalAssembly
            }

            return $null
        }

        { Initialize-SetupMsalAssembly -ModuleBase $moduleBase } |
            Should -Throw '*incompatible Microsoft.Identity.Client version*'
    }

    It 'finds compatible MSAL assets in a nested packaged framework directory' {
        $moduleBase = Join-Path $TestDrive 'nested-dataverse-module'
        $targetFramework = if ($PSVersionTable.PSEdition -eq 'Core') { 'netstandard2.0' } else { 'net472' }
        $targetDirectory = Join-Path (Join-Path $moduleBase 'nested') $targetFramework
        New-Item -ItemType Directory -Path $targetDirectory -Force | Out-Null
        $corePath = Join-Path $targetDirectory 'Microsoft.Identity.Client.dll'
        $brokerPath = Join-Path $targetDirectory 'Microsoft.Identity.Client.Broker.dll'
        Set-Content -LiteralPath $corePath -Value ''
        Set-Content -LiteralPath $brokerPath -Value ''

        $paths = Get-SetupMsalAssemblyPath -ModuleBase $moduleBase

        $paths.CorePath | Should -Be $corePath
        $paths.BrokerPath | Should -Be $brokerPath
    }
}

Describe 'Common module version management' {
    It 'selects only the requested version from available modules' {
        Mock Get-Module {
            @(
                [pscustomobject]@{ Version = [version]'1.0.0' }
                [pscustomobject]@{ Version = [version]'2.0.0' }
            )
        }

        (Get-ModuleAvailableExact -Name 'SetupTestModule' -RequiredVersion '2.0.0').Version |
            Should -Be ([version]'2.0.0')
    }

    It 'downloads and verifies an exact version when it is not initially discoverable' {
        $script:moduleAvailabilityCalls = 0
        Mock Get-Module {
            $script:moduleAvailabilityCalls++
            if ($script:moduleAvailabilityCalls -eq 1) {
                return
            }

            [pscustomobject]@{ Version = [version]'1.2.3' }
        }
        Mock Get-PackageProvider { [pscustomobject]@{ Name = 'NuGet' } }
        Mock Save-Module {}
        Mock Import-Module {}

        Import-RequiredModuleVersion -Name 'SetupTestModule' -RequiredVersion '1.2.3' -Destination $TestDrive

        Should -Invoke Save-Module -Times 1 -Exactly -ParameterFilter {
            $Name -eq 'SetupTestModule' -and $RequiredVersion -eq '1.2.3' -and $Path -eq $TestDrive
        }
        Should -Invoke Import-Module -Times 1 -Exactly -ParameterFilter {
            $Name -eq 'SetupTestModule' -and $RequiredVersion -eq '1.2.3' -and $Force
        }
    }

    It 'installs NuGet for the current user before saving when the provider is missing' {
        Mock Get-PackageProvider { $null }
        Mock Install-PackageProvider {}
        Mock Save-Module {}

        Save-ModuleExact -Name 'SetupTestModule' -RequiredVersion '1.2.3' -Destination $TestDrive

        Should -Invoke Install-PackageProvider -Times 1 -Exactly -ParameterFilter {
            $Name -eq 'NuGet' -and $Scope -eq 'CurrentUser'
        }
        Should -Invoke Save-Module -Times 1 -Exactly -ParameterFilter {
            $Name -eq 'SetupTestModule' -and $RequiredVersion -eq '1.2.3'
        }
    }

    It 'loads PackageManagement and PowerShellGet when their commands are not available' {
        Mock Get-Command {
            if ($Name -in @('Get-PackageProvider', 'Save-Module')) {
                return $null
            }

            Microsoft.PowerShell.Management\Get-Command @PSBoundParameters
        } -ParameterFilter {
            $Name -in @('Get-PackageProvider', 'Save-Module')
        }
        Mock Import-Module {}
        Mock Install-SetupGalleryModule {}
        Mock Get-PackageProvider { [pscustomobject]@{ Name = 'NuGet' } }
        Mock Save-Module {}

        Save-ModuleExact -Name 'SetupTestModule' -RequiredVersion '1.2.3' -Destination $TestDrive

        Should -Invoke Import-Module -Times 1 -Exactly -ParameterFilter {
            $Name -eq 'PackageManagement' -and $ErrorAction -eq 'Stop'
        }
        Should -Invoke Import-Module -Times 1 -Exactly -ParameterFilter {
            $Name -eq 'PowerShellGet' -and $ErrorAction -eq 'Stop'
        }
    }

    It 'bootstraps missing PowerShell 5 package modules from the Gallery' {
        Mock Get-Command {
            if ($Name -in @('Get-PackageProvider', 'Save-Module')) {
                return $null
            }

            Microsoft.PowerShell.Management\Get-Command @PSBoundParameters
        } -ParameterFilter {
            $Name -in @('Get-PackageProvider', 'Save-Module')
        }
        Mock Get-Module { $null } -ParameterFilter {
            $Name -in @('PackageManagement', 'PowerShellGet')
        }
        $script:packageModuleImportAttempts = @{}
        Mock Import-Module {
            $attempts = if ($script:packageModuleImportAttempts.ContainsKey($Name)) {
                $script:packageModuleImportAttempts[$Name] + 1
            }
            else {
                1
            }
            $script:packageModuleImportAttempts[$Name] = $attempts
            if ($script:packageModuleImportAttempts[$Name] -eq 1) {
                throw [System.Management.Automation.CommandNotFoundException]::new('Package module missing.')
            }
        }
        Mock Install-SetupGalleryModule {}
        Mock Get-PackageProvider { [pscustomobject]@{ Name = 'NuGet' } }
        Mock Save-Module {}

        Save-ModuleExact -Name 'SetupTestModule' -RequiredVersion '1.2.3' -Destination $TestDrive

        Should -Invoke Install-SetupGalleryModule -Times 1 -Exactly -ParameterFilter {
            $Name -eq 'PackageManagement' -and $Version -eq '1.4.8.1'
        }
        Should -Invoke Install-SetupGalleryModule -Times 1 -Exactly -ParameterFilter {
            $Name -eq 'PowerShellGet' -and $Version -eq '2.2.5'
        }
    }
}

Describe 'Setup authentication helpers' {
    BeforeAll {
        if (-not ('Microsoft.Identity.Client.PublicClientApplicationBuilder' -as [type])) {
            Add-Type -TypeDefinition 'namespace Microsoft.Identity.Client { public class PublicClientApplicationBuilder {} }'
        }
        if (-not ('Microsoft.Identity.Client.DeviceCodeResult' -as [type])) {
            Add-Type -TypeDefinition 'namespace Microsoft.Identity.Client { public class DeviceCodeResult { public string Message { get; set; } } }'
        }
        if (-not ('Alm4DataverseSetupTests.MsalTestException' -as [type])) {
            Add-Type -TypeDefinition 'namespace Alm4DataverseSetupTests { public class MsalTestException : System.Exception { public string ErrorCode { get; private set; } public MsalTestException(string message, string errorCode) : base(message) { this.ErrorCode = errorCode; } } }'
        }

        function New-SetupTestMsalTask {
            [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Builds an in-memory MSAL test double and does not change external state.')]
            param(
                [Parameter()][object]$Result
            )

            $task = [pscustomobject]@{ Result = $Result }
            $task | Add-Member -MemberType ScriptMethod -Name GetAwaiter -Value { return $this }
            $task | Add-Member -MemberType ScriptMethod -Name GetResult -Value { return $this.Result }
            return $task
        }

        function New-SetupTestMsalApplication {
            [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Builds an in-memory MSAL test double and does not change external state.')]
            param(
                [Parameter(Mandatory)][AllowEmptyCollection()][object[]]$Accounts,
                [Parameter()][object]$AuthenticationResult,
                [Parameter()][object]$InteractiveResult,
                [Parameter()][object]$InteractiveException,
                [Parameter()][object]$DeviceCodeAuthenticationResult,
                [Parameter()][string]$DeviceCodeMessage = 'Device code instructions'
            )

            $cache = [pscustomobject]@{}
            $cache | Add-Member -MemberType ScriptMethod -Name SerializeMsalV3 -Value { return [byte[]]@() }

            $accountTask = New-SetupTestMsalTask -Result $Accounts
            $accountTaskAccessor = { return $accountTask }.GetNewClosure()

            $application = [pscustomobject]@{
                UserTokenCache   = $cache
                LastScopes       = @()
                LastAccount      = $null
                InteractiveCalls = 0
                DeviceCodeCalls  = 0
                DeviceCodeScopes = @()
            }
            $application | Add-Member -MemberType ScriptMethod -Name GetAccountsAsync -Value $accountTaskAccessor

            if ($null -ne $AuthenticationResult) {
                $authenticationTask = New-SetupTestMsalTask -Result $AuthenticationResult

                $silentBuilder = [pscustomobject]@{}
                $silentBuilder | Add-Member -MemberType ScriptMethod -Name ExecuteAsync -Value {
                    return $authenticationTask
                }.GetNewClosure()
                $acquireTokenSilent = {
                    param($Scopes, $Account)
                    $this.LastScopes = @($Scopes)
                    $this.LastAccount = $Account
                    return $silentBuilder
                }.GetNewClosure()
                $application | Add-Member -MemberType ScriptMethod -Name AcquireTokenSilent -Value $acquireTokenSilent
            }

            if ($null -ne $InteractiveResult -or $null -ne $InteractiveException) {
                $interactiveTask = New-SetupTestMsalTask -Result $InteractiveResult
                $interactiveBuilder = [pscustomobject]@{}
                $interactiveBuilder | Add-Member -MemberType ScriptMethod -Name WithPrompt -Value { return $this }
                $interactiveBuilder | Add-Member -MemberType ScriptMethod -Name WithLoginHint -Value { return $this }
                $interactiveBuilder | Add-Member -MemberType ScriptMethod -Name ExecuteAsync -Value {
                    if ($null -ne $InteractiveException) {
                        throw $InteractiveException
                    }

                    return $interactiveTask
                }.GetNewClosure()
                $acquireTokenInteractive = {
                    param($Scopes)
                    $this.InteractiveCalls++
                    $this.LastScopes = @($Scopes)
                    return $interactiveBuilder
                }.GetNewClosure()
                $application | Add-Member -MemberType ScriptMethod -Name AcquireTokenInteractive -Value $acquireTokenInteractive
            }

            if ($null -ne $DeviceCodeAuthenticationResult) {
                $deviceCodeTask = New-SetupTestMsalTask -Result $DeviceCodeAuthenticationResult
                $deviceCodeBuilder = [pscustomobject]@{}
                $deviceCodeBuilder | Add-Member -MemberType ScriptMethod -Name ExecuteAsync -Value {
                    return $deviceCodeTask
                }.GetNewClosure()
                $deviceCodeMessage = $DeviceCodeMessage
                $acquireTokenWithDeviceCode = {
                    param($Scopes, $Callback)
                    $this.DeviceCodeCalls++
                    $this.DeviceCodeScopes = @($Scopes)
                    $deviceCodeResult = [Microsoft.Identity.Client.DeviceCodeResult]::new()
                    $deviceCodeResult.Message = $deviceCodeMessage
                    $null = $Callback.Invoke($deviceCodeResult)
                    return $deviceCodeBuilder
                }.GetNewClosure()
                $application | Add-Member -MemberType ScriptMethod -Name AcquireTokenWithDeviceCode -Value $acquireTokenWithDeviceCode
            }

            return $application
        }
    }

    BeforeEach {
        Mock Get-Module { $null }
        Mock Initialize-SetupMsalAssembly {}
        Mock New-DirectoryIfMissing {}
        Mock Test-Path { $false }
        $env:DISPLAY = $null
        $env:WAYLAND_DISPLAY = $null
        $script:entraApplicationCache = @{}
        Remove-Variable -Name SetupPreferredUsername -Scope Script -ErrorAction SilentlyContinue
        Remove-Variable -Name MsalApp -Scope Script -ErrorAction SilentlyContinue
        Remove-Variable -Name SetupPreferredUsername -Scope Script -ErrorAction SilentlyContinue
    }

    It 'lists distinct nonblank cached usernames without acquiring a token' {
        $accounts = @(
            [pscustomobject]@{ Username = 'first@example.invalid' }
            [pscustomobject]@{ Username = 'first@example.invalid' }
            [pscustomobject]@{ Username = '' }
            [pscustomobject]@{ Username = 'second@example.invalid' }
        )
        $script:MsalApp = New-SetupTestMsalApplication -Accounts $accounts

        @(Get-AuthToken -ResourceUrl 'https://api.example.invalid/' -ListAccountsOnly) |
            Should -Be @('first@example.invalid', 'second@example.invalid')
        Should -Invoke Initialize-SetupMsalAssembly -Times 1 -Exactly
    }

    It 'acquires a silent token with the normalized scope and preferred cached account' {
        $accounts = @(
            [pscustomobject]@{ Username = 'first@example.invalid' }
            [pscustomobject]@{ Username = 'second@example.invalid' }
        )
        $authenticationResult = [pscustomobject]@{ ResultName = 'silent-result' }
        $script:MsalApp = New-SetupTestMsalApplication -Accounts $accounts -AuthenticationResult $authenticationResult

        $result = Get-AuthToken -ResourceUrl 'https://api.example.invalid/' -PreferredUsername 'SECOND@example.invalid'

        $result.ResultName | Should -Be 'silent-result'
        $script:MsalApp.LastScopes | Should -Be @('https://api.example.invalid/.default')
        $script:MsalApp.LastAccount.Username | Should -Be 'second@example.invalid'
    }

    It 'uses the setup-selected Azure account when no per-call preference is supplied' {
        $accounts = @(
            [pscustomobject]@{ Username = 'first@example.invalid' }
            [pscustomobject]@{ Username = 'second@example.invalid' }
        )
        $authenticationResult = [pscustomobject]@{
            ResultName = 'selected-result'
            Account    = [pscustomobject]@{ Username = 'second@example.invalid' }
        }
        $script:MsalApp = New-SetupTestMsalApplication -Accounts $accounts -AuthenticationResult $authenticationResult

        $result = Get-AuthToken -ResourceUrl 'https://api.example.invalid/' -PreferredUsername 'second@example.invalid'

        $result.ResultName | Should -Be 'selected-result'
        $script:SetupPreferredUsername | Should -Be 'second@example.invalid'

        Get-AuthToken -ResourceUrl 'https://api.example.invalid/' | Out-Null
        $script:MsalApp.LastAccount.Username | Should -Be 'second@example.invalid'
    }

    It 'does not fall back to another cached Azure account when the selected account is absent' {
        $script:SetupPreferredUsername = 'selected@example.invalid'
        $script:MsalApp = New-SetupTestMsalApplication `
            -Accounts @([pscustomobject]@{ Username = 'first@example.invalid' }) `
            -AuthenticationResult ([pscustomobject]@{ ResultName = 'silent-result' })

        Get-AuthToken -ResourceUrl 'https://api.example.invalid/' -SilentOnly | Should -BeNullOrEmpty

        $script:MsalApp.LastAccount | Should -BeNullOrEmpty
    }

    It 'uses a device code when no browser can be launched' {
        Mock Get-SetupHostPlatform { 'Linux' }
        Mock Get-Command { $null }
        $script:MsalApp = New-SetupTestMsalApplication -Accounts @() -DeviceCodeAuthenticationResult ([pscustomobject]@{ ResultName = 'device-result' })
        $originalOut = [System.Console]::Out
        $output = [System.IO.StringWriter]::new()
        [System.Console]::SetOut($output)
        try {
            $result = Get-AuthToken -ResourceUrl 'https://api.example.invalid/'
        }
        finally {
            [System.Console]::SetOut($originalOut)
        }

        $result.ResultName | Should -Be 'device-result'
        $script:MsalApp.InteractiveCalls | Should -Be 0
        $script:MsalApp.DeviceCodeCalls | Should -Be 1
        $script:MsalApp.DeviceCodeScopes | Should -Be @('https://api.example.invalid/.default')
        $output.ToString() | Should -BeLike '*Device code instructions*'
    }

    It 'retries with a device code when the browser cannot be opened' {
        $env:DISPLAY = ':0'
        Mock Get-SetupHostPlatform { 'Linux' }
        Mock Get-Command { [pscustomobject]@{ Name = $Name } }
        Mock Write-Host {}
        Mock Write-Warning {}
        $interactiveException = [Alm4DataverseSetupTests.MsalTestException]::new('Unable to open a web page using xdg-open', 'linux_xdg_open_failed')
        $script:MsalApp = New-SetupTestMsalApplication -Accounts @() -InteractiveException $interactiveException -DeviceCodeAuthenticationResult ([pscustomobject]@{ ResultName = 'device-result' })

        $result = Get-AuthToken -ResourceUrl 'https://api.example.invalid/'

        $result.ResultName | Should -Be 'device-result'
        $script:MsalApp.InteractiveCalls | Should -Be 1
        $script:MsalApp.DeviceCodeCalls | Should -Be 1
        Should -Invoke Write-Warning -Times 1 -Exactly
    }

    It 'publishes a waiting message while interactive Azure sign-in is pending' {
        Mock Get-SetupAuthenticationMode { 'Interactive' }
        Mock Get-SetupWebHost { [pscustomobject]@{} }
        Mock Publish-SetupWebBusy {}
        $script:MsalApp = New-SetupTestMsalApplication -Accounts @() -InteractiveResult ([pscustomobject]@{ ResultName = 'interactive-result' })

        $result = Get-AuthToken -ResourceUrl 'https://api.example.invalid/'

        $result.ResultName | Should -Be 'interactive-result'
        Should -Invoke Publish-SetupWebBusy -Times 1 -Exactly -ParameterFilter {
            $Message -eq 'Waiting for Azure sign-in in your browser...'
        }
        Should -Invoke Publish-SetupWebBusy -Times 1 -Exactly -ParameterFilter {
            $Message -eq 'Completing Azure sign-in...'
        }
    }

    It 'does not use a device code for other sign-in failures' {
        Mock Get-SetupAuthenticationMode { 'Interactive' }
        Mock Write-Error {}
        $interactiveException = [Alm4DataverseSetupTests.MsalTestException]::new('User cancelled', 'authentication_canceled')
        $script:MsalApp = New-SetupTestMsalApplication -Accounts @() -InteractiveException $interactiveException

        { Get-AuthToken -ResourceUrl 'https://api.example.invalid/' } |
            Should -Throw -ExpectedMessage '*User cancelled*'

        $script:MsalApp.DeviceCodeCalls | Should -Be 0
    }
}

Describe 'Setup sign-in mode selection' {
    BeforeEach {
        $env:DISPLAY = $null
        $env:WAYLAND_DISPLAY = $null
        $script:SetupUseDeviceAuthentication = $false
    }

    It 'uses browser sign-in on Windows' {
        Mock Get-SetupHostPlatform { 'Windows' }
        Get-SetupAuthenticationMode | Should -Be 'Interactive'
    }

    It 'uses browser sign-in in web setup on Windows by default' {
        Mock Get-SetupHostPlatform { 'Windows' }
        Mock Get-SetupWebHost { [pscustomobject]@{} }
        Get-SetupAuthenticationMode | Should -Be 'Interactive'
    }

    It 'uses device code when explicitly requested in web setup' {
        Mock Get-SetupHostPlatform { 'Windows' }
        Mock Get-SetupWebHost { [pscustomobject]@{} }
        $script:SetupUseDeviceAuthentication = $true
        Get-SetupAuthenticationMode | Should -Be 'DeviceCode'
    }

    It 'uses browser sign-in on macOS' {
        Mock Get-SetupHostPlatform { 'macOS' }
        Get-SetupAuthenticationMode | Should -Be 'Interactive'
    }

    It 'uses device code on an unknown platform that cannot open a browser' {
        Mock Get-SetupHostPlatform { 'Unknown' }
        Get-SetupAuthenticationMode | Should -Be 'DeviceCode'
    }

    It 'uses device code on Linux without a graphical session or launcher' {
        Mock Get-SetupHostPlatform { 'Linux' }
        Mock Get-Command { $null }
        Get-SetupAuthenticationMode | Should -Be 'DeviceCode'
    }

    It 'uses browser sign-in on Linux with a graphical session and launcher' {
        $env:DISPLAY = ':0'
        Mock Get-SetupHostPlatform { 'Linux' }
        Mock Get-Command { [pscustomobject]@{ Name = $Name } }
        Get-SetupAuthenticationMode | Should -Be 'Interactive'
    }

    It 'uses device code when a launcher exists without a graphical session' {
        Mock Get-SetupHostPlatform { 'Linux' }
        Mock Get-Command { [pscustomobject]@{ Name = $Name } } -ParameterFilter { $Name -ne 'wslview' }
        Mock Get-Command { $null } -ParameterFilter { $Name -eq 'wslview' }
        Get-SetupAuthenticationMode | Should -Be 'DeviceCode'
    }

    It 'uses browser sign-in in WSL because wslview opens the Windows browser' {
        Mock Get-SetupHostPlatform { 'Linux' }
        Mock Get-Command { $null } -ParameterFilter { $Name -ne 'wslview' }
        Mock Get-Command { [pscustomobject]@{ Name = $Name } } -ParameterFilter { $Name -eq 'wslview' }
        Get-SetupAuthenticationMode | Should -Be 'Interactive'
    }
}

Describe 'Setup browser launch failure detection' {
    It 'treats the MSAL browser error code as a launch failure' {
        $exception = [Alm4DataverseSetupTests.MsalTestException]::new('browser error', 'linux_xdg_open_failed')
        $record = [System.Management.Automation.ErrorRecord]::new($exception, 'id', [System.Management.Automation.ErrorCategory]::NotSpecified, $null)

        Test-SetupBrowserLaunchFailure -ErrorRecord $record | Should -BeTrue
    }

    It 'treats the MSAL browser error message as a launch failure' {
        $exception = [System.Exception]::new('Unable to open a web page using xdg-open ...')
        $record = [System.Management.Automation.ErrorRecord]::new($exception, 'id', [System.Management.Automation.ErrorCategory]::NotSpecified, $null)

        Test-SetupBrowserLaunchFailure -ErrorRecord $record | Should -BeTrue
    }

    It 'does not treat other sign-in failures as browser launch failures' {
        $exception = [Alm4DataverseSetupTests.MsalTestException]::new('User cancelled', 'authentication_canceled')
        $record = [System.Management.Automation.ErrorRecord]::new($exception, 'id', [System.Management.Automation.ErrorCategory]::NotSpecified, $null)

        Test-SetupBrowserLaunchFailure -ErrorRecord $record | Should -BeFalse
    }
}

Describe 'Setup authentication reference resolution' {
    BeforeAll {
        function Get-DataverseEnvironmentCatalog {}
    }

    BeforeEach {
        $script:entraApplicationCache = @{}
    }

    It 'returns the configured fallback for blank or unresolved environment URLs' {
        Resolve-DataverseEnvironmentFriendlyName -EnvironmentUrl '' -FallbackName 'Configured name' |
            Should -Be 'Configured name'

        Mock Get-DataverseEnvironmentCatalog { throw 'Catalog unavailable' }
        Resolve-DataverseEnvironmentFriendlyName -EnvironmentUrl 'https://org.example.invalid' -FallbackName 'Configured name' |
            Should -Be 'Configured name'
    }

    It 'resolves an environment friendly name by normalized endpoint URL' {
        Mock Get-DataverseEnvironmentCatalog {
            @(
                [pscustomobject]@{
                    Endpoints    = @{ WebApplication = 'https://org.example.invalid/' }
                    FriendlyName = 'Development'
                }
            )
        }

        Resolve-DataverseEnvironmentFriendlyName -EnvironmentUrl 'https://org.example.invalid' -FallbackName 'Configured name' |
            Should -Be 'Development'
    }

    It 'returns and caches matching Graph application metadata' {
        Mock Get-AuthToken { [pscustomobject]@{ AccessToken = '' } }
        Mock Invoke-RestMethod {
            [pscustomobject]@{
                value = @(
                    [pscustomobject]@{
                        id          = 'application-object'
                        appId       = 'application-client'
                        displayName = 'Setup application'
                    }
                )
            }
        }

        $application = Resolve-EntraIdApplicationByAppId -ApplicationId 'application-client' -TenantId 'tenant.example.invalid'
        $cachedApplication = Resolve-EntraIdApplicationByAppId -ApplicationId 'application-client' -TenantId 'tenant.example.invalid'

        $application.displayName | Should -Be 'Setup application'
        $cachedApplication.id | Should -Be 'application-object'
        Should -Invoke Invoke-RestMethod -Times 1 -Exactly
    }

    It 'caches an unavailable application when Graph token access is denied' {
        Mock Get-AuthToken {
            throw [System.Net.Http.HttpRequestException]::new(
                'Request failed',
                $null,
                [System.Net.HttpStatusCode]::Forbidden
            )
        }
        Mock Invoke-RestMethod {}
        Mock Write-Warning {}

        Resolve-EntraIdApplicationByAppId -ApplicationId 'denied-client' -TenantId 'tenant.example.invalid' |
            Should -BeNullOrEmpty
        Resolve-EntraIdApplicationByAppId -ApplicationId 'denied-client' -TenantId 'tenant.example.invalid' |
            Should -BeNullOrEmpty

        Should -Invoke Get-AuthToken -Times 1 -Exactly
        Should -Invoke Write-Warning -Times 1 -Exactly -ParameterFilter {
            $Message -like '*Existing credentials can still be reused*'
        }
        Should -Invoke Invoke-RestMethod -Times 0 -Exactly
    }

    It 'caches an unavailable application when Graph token acquisition requires admin consent' {
        Mock Get-AuthToken {
            throw 'AADSTS65001: The user or administrator has not consented to use the application.'
        }
        Mock Invoke-RestMethod {}
        Mock Write-Warning {}

        Resolve-EntraIdApplicationByAppId -ApplicationId 'consent-client' -TenantId 'tenant.example.invalid' |
            Should -BeNullOrEmpty
        Resolve-EntraIdApplicationByAppId -ApplicationId 'consent-client' -TenantId 'tenant.example.invalid' |
            Should -BeNullOrEmpty

        Should -Invoke Get-AuthToken -Times 1 -Exactly
        Should -Invoke Write-Warning -Times 1 -Exactly -ParameterFilter {
            $Message -like '*Existing credentials can still be reused*'
        }
        Should -Invoke Invoke-RestMethod -Times 0 -Exactly
    }

    It 'caches an unavailable application when its Graph read is denied' {
        Mock Get-AuthToken { [pscustomobject]@{ AccessToken = 'fake-token' } }
        Mock Invoke-RestMethod {
            throw [Microsoft.PowerShell.Commands.HttpResponseException]::new(
                'Forbidden',
                [System.Net.Http.HttpResponseMessage]::new([System.Net.HttpStatusCode]::Forbidden))
        }
        Mock Write-Warning {}

        Resolve-EntraIdApplicationByAppId -ApplicationId 'denied-client' -TenantId 'tenant.example.invalid' |
            Should -BeNullOrEmpty
        Resolve-EntraIdApplicationByAppId -ApplicationId 'denied-client' -TenantId 'tenant.example.invalid' |
            Should -BeNullOrEmpty

        Should -Invoke Get-AuthToken -Times 1 -Exactly
        Should -Invoke Invoke-RestMethod -Times 1 -Exactly
        Should -Invoke Write-Warning -Times 1 -Exactly -ParameterFilter {
            $Message -like '*signed-in account lacks permission*'
        }
    }

    It 'caches Graph misses and rejects blank identifiers before authenticating' {
        Mock Get-AuthToken { [pscustomobject]@{ AccessToken = '' } }
        Mock Invoke-RestMethod { [pscustomobject]@{ value = @() } }

        Resolve-EntraIdApplicationByAppId -ApplicationId '' -TenantId 'tenant.example.invalid' |
            Should -BeNullOrEmpty
        Resolve-EntraIdApplicationByAppId -ApplicationId 'application-client' -TenantId 'tenant.example.invalid' |
            Should -BeNullOrEmpty
        Resolve-EntraIdApplicationByAppId -ApplicationId 'application-client' -TenantId 'tenant.example.invalid' |
            Should -BeNullOrEmpty

        Should -Invoke Get-AuthToken -Times 1 -Exactly
        Should -Invoke Invoke-RestMethod -Times 1 -Exactly
    }
}

Describe 'Setup access token preauthentication' {
    It 'normalizes the resource and returns a token acquired with the requested tenant' {
        Mock Get-AuthToken { [pscustomobject]@{ AccessToken = 'fake-token' } }

        Get-SetupAccessToken -ResourceUrl 'https://test.example.com/api/data/v9.2' -TenantId 'example.com' |
            Should -Be 'fake-token'

        Should -Invoke Get-AuthToken -Times 1 -Exactly -ParameterFilter {
            $ResourceUrl -eq 'https://test.example.com' -and $TenantId -eq 'example.com'
        }

        Get-SetupAccessToken -ResourceUrl 'https://test.example.com' -SilentOnly | Should -Be 'fake-token'
        Should -Invoke Get-AuthToken -Times 1 -Exactly -ParameterFilter {
            $ResourceUrl -eq 'https://test.example.com' -and $SilentOnly
        }
    }

    It 'rejects invalid resources and missing access tokens' {
        Mock Get-AuthToken { throw 'Unexpected authentication' }
        { Get-SetupAccessToken -ResourceUrl 'relative/resource' } |
            Should -Throw '*valid HTTP(S) resource URL*'
        Should -Invoke Get-AuthToken -Times 0 -Exactly

        Mock Get-AuthToken { [pscustomobject]@{ AccessToken = '' } }
        { Get-SetupAccessToken -ResourceUrl 'https://test.example.com' } |
            Should -Throw '*did not return an access token*'
    }
}

Describe 'Setup access token callbacks' {
    It 'returns the captured token from a worker task without reacquiring it' {
        Mock Get-AuthToken { [pscustomobject]@{ AccessToken = 'fake-token' } }
        $callback = Get-SetupAccessTokenCallback -ResourceUrl 'https://test.example.com/api/data/v9.2' -TenantId 'example.com'
        $task = [Alm4DataverseSetupAccessTokenTestRunner]::Invoke($callback, 'https://test.example.com/api/data/v9.2')

        if (-not $task.Wait([TimeSpan]::FromSeconds(5))) {
            throw 'The worker callback did not complete.'
        }

        $task.Result.Count | Should -Be 1
        $task.Result[0] | Should -Be 'fake-token'
        Should -Invoke Get-AuthToken -Times 1 -Exactly -ParameterFilter {
            $ResourceUrl -eq 'https://test.example.com' -and $TenantId -eq 'example.com'
        }
    }

    It 'rejects a callback request for a different resource' {
        Mock Get-AuthToken { [pscustomobject]@{ AccessToken = 'fake-token' } }
        $callback = Get-SetupAccessTokenCallback -ResourceUrl 'https://test.example.com' -TenantId 'example.com'

        { & $callback 'https://other.example.com/api/data/v9.2' } |
            Should -Throw '*unexpected resource*'
    }
}

Describe 'Setup status callback state' {
    BeforeAll {
        # The embedded Spectre substitute captures renderables and dequeues prompt answers;
        # it tests wrapper contracts, not terminal rendering.
        . (Join-Path $PSScriptRoot 'helpers/SpectreTestTypes.ps1')
        Add-TestSpectreType
    }

    It 'does not repeat a completed operation when the output panel fails' {
        Mock Initialize-SpectreConsole {}
        Mock Show-SetupActivityOutputPanel { throw 'Display failed' }
        # Shared mutable state crosses the status delegate boundary and reveals an accidental
        # retry of a completed side effect when only rendering the result failed.
        $executionState = @{ Count = 0 }
        $result = Invoke-WithSpectreStatus -Status 'Test operation' -CaptureOutputInPanel -ScriptBlock {
            $executionState.Count++
            [pscustomobject]@{ Value = 42 }
        }
        $executionState.Count | Should -Be 1
        $result.Value | Should -Be 42
    }

    It 'shows the inner PowerShell error location for a wrapped status callback failure' {
        Mock Initialize-SpectreConsole {}
        Mock Select-FromMenu { 1 }
        [Spectre.Console.AnsiConsole]::Clear()

        $innerException = $null
        try {
            $null.ToString()
        }
        catch {
            $innerException = $_.Exception
        }
        $script:statusCallbackException = [System.Reflection.TargetInvocationException]::new('Status callback failed', $innerException)

        {
            Invoke-WithErrorHandling -OperationName 'Test callback' -StatusMessage 'Running test callback' -CaptureOutputInPanel -ScriptBlock {
                throw $script:statusCallbackException
            }
        } | Should -Throw '*Setup aborted by user after error in Test callback*'

        $output = [Spectre.Console.AnsiConsole]::Output -join [Environment]::NewLine
        $output | Should -Match 'Inner Error Type'
        $output | Should -Match 'You cannot call a method on a null-valued expression'
        $output | Should -Match 'Inner Location'
        $output | Should -Match 'SetupCommon.Tests.ps1'
        $output | Should -Match 'Inner Stack Trace'
    }
}

Describe 'Setup selector state transitions' {
    BeforeEach {
        Set-Variable -Name SetupCommandBindingOverrides -Scope Global -Value @{}
        Mock Initialize-SpectreConsole {}
        Mock Write-SetupConsoleBar { $false }
        # Resolve answers against the current menu instead of hard-coded indexes; unexpected
        # extra prompts fail immediately rather than silently navigating a different branch.
        $script:menuAnswers = [System.Collections.Generic.Queue[object]]::new()
        $script:textAnswers = [System.Collections.Generic.Queue[string]]::new()
        $script:menuSections = @()
        Mock Select-FromMenu {
            if ($script:menuAnswers.Count -eq 0) { throw "Unexpected menu: $Title" }
            $script:menuSections = @($MenuSections)
            $answer = $script:menuAnswers.Dequeue()
            if ($answer -is [scriptblock]) { $answer = & $answer $Items }
            if ($answer -is [System.Collections.IDictionary] -and $answer.Contains('Kind')) {
                return [pscustomobject]$answer
            }
            $index = [array]::IndexOf($Items, $answer)
            if ($index -lt 0) { throw "Unavailable answer '$answer' in '$Title': $($Items -join ', ')" }
            $index
        }
        Mock Read-TextWithDefault {
            if ($script:textAnswers.Count -eq 0) { throw "Unexpected text prompt: $Prompt" }
            $script:textAnswers.Dequeue()
        }
    }
    AfterEach {
        Remove-Variable -Name SetupCommandBindingOverrides -Scope Global -ErrorAction SilentlyContinue
    }

    It 'opens the add setting picker from a subitem' {
        $catalogEntry = @(Get-SetupConfigurationSettingCatalog |
                Where-Object { $_.Type -eq 'organizationSettings' } |
                Select-Object -First 1)[0]
        $script:menuAnswers.Enqueue("$($catalogEntry.Type): $($catalogEntry.Name) [$($catalogEntry.ValueType)] - $($catalogEntry.Description)")
        $script:menuAnswers.Enqueue('Before deployment')

        $result = Invoke-SetupConfigurationSettingsEditor `
            -InitialSettings @{} `
            -HelpDocRelativePath 'docs/setup/configuration-settings.md' `
            -HelpRef 'stable' `
            -InitialEditTarget ([pscustomobject]@{ Kind = 'AddConfigurationSetting' })

        $result[$catalogEntry.Type].Contains($catalogEntry.Name) | Should -BeTrue
        $script:menuAnswers.Count | Should -Be 0
    }

    It 'moves a configured setting between pre- and post-deployment maps' {
        foreach ($answer in @(
                '  powerPlatformSettings: PowerApps_AllowCodeApps = $true'
                'Move to after post-deployment hook'
                'Done'
            )) {
            $script:menuAnswers.Enqueue($answer)
        }

        $result = Invoke-SetupConfigurationSettingsEditor `
            -InitialSettings @{ powerPlatformSettings = @{ PowerApps_AllowCodeApps = '$true' } } `
            -HelpDocRelativePath 'docs/setup/configuration-settings.md' `
            -HelpRef 'stable'

        $result.powerPlatformSettings.Contains('PowerApps_AllowCodeApps') | Should -BeFalse
        $result.postDeployPowerPlatformSettings.PowerApps_AllowCodeApps | Should -Be '$true'
        $script:menuAnswers.Count | Should -Be 0
    }

    It 'moves an OrgDbOrgSettings entry between deployment phases' {
        foreach ($answer in @(
                '  orgDbOrgSettings: MaxChildBatchSize = 100'
                'Move to after post-deployment hook'
                'Done'
            )) {
            $script:menuAnswers.Enqueue($answer)
        }

        $result = Invoke-SetupConfigurationSettingsEditor `
            -InitialSettings @{ orgDbOrgSettings = @{ MaxChildBatchSize = '100' } } `
            -HelpDocRelativePath 'docs/setup/configuration-settings.md' `
            -HelpRef 'stable'

        $result.orgDbOrgSettings.Contains('MaxChildBatchSize') | Should -BeFalse
        $result.postDeployOrgDbOrgSettings.MaxChildBatchSize | Should -Be '100'
        $script:menuAnswers.Count | Should -Be 0
    }

    It 'adds, reorders and removes solutions without changing their identity' {
        Mock Read-YesNo { $true }
        $selectSecondSolution = { param($items) @($items | Where-Object { $_ -like '2. Two (two) -*' })[0] }
        foreach ($answer in @('Add a solution', 'One (one)', 'Add a solution', 'Two (two)', $selectSecondSolution, 'Move up', 'Move down', 'Remove solution', 'Done')) { $script:menuAnswers.Enqueue($answer) }
        $solutions = @([pscustomobject]@{ friendlyname = 'One'; uniquename = 'one' }, [pscustomobject]@{ friendlyname = 'Two'; uniquename = 'two' })
        $selected = @(Select-OrderedSolution -AvailableSolutions $solutions)
        $selected.Count | Should -Be 1
        $selected[0] | Should -Be $solutions[0]
        $script:menuAnswers.Count | Should -Be 0
    }

    It 'opens a selected solution directly from a solution subitem' {
        foreach ($answer in @('Move up', 'Done')) { $script:menuAnswers.Enqueue($answer) }
        $solutions = @(
            [pscustomobject]@{ friendlyname = 'One'; uniquename = 'one' }
            [pscustomobject]@{ friendlyname = 'Two'; uniquename = 'two' }
        )

        $selected = @(Select-OrderedSolution -AvailableSolutions $solutions -InitiallySelectedSolutions $solutions -InitialSolutionName 'two')

        $selected.uniquename | Should -Be @('two', 'one')
        $script:menuAnswers.Count | Should -Be 0
    }

    It 'moves a selected solution directly from its table row action' {
        $script:menuAnswers.Enqueue(@{ Kind = 'RowAction'; Index = 2; Action = 'MoveUp' })
        $script:menuAnswers.Enqueue('Done')
        $solutions = @(
            [pscustomobject]@{ friendlyname = 'One'; uniquename = 'one' }
            [pscustomobject]@{ friendlyname = 'Two'; uniquename = 'two' }
        )

        $selected = @(Select-OrderedSolution -AvailableSolutions $solutions -InitiallySelectedSolutions $solutions)

        $selected.uniquename | Should -Be @('two', 'one')
    }

    It 'edits advanced solution settings from the solution action menu' {
        $codeAppPath = Join-Path $TestDrive 'code-apps/portal'
        New-Item -ItemType Directory -Path $codeAppPath -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $codeAppPath 'package.json') -Value '{}'
        Set-Content -LiteralPath (Join-Path $codeAppPath 'package-lock.json') -Value '{}'
        Set-Content -LiteralPath (Join-Path $codeAppPath 'power.config.json') -Value '{"appDisplayName":"Portal"}'
        $solution = [pscustomobject]@{ friendlyname = 'One'; uniquename = 'one' }
        $settings = @{}

        # Advanced menu labels carry current values, so resolve them by prefix.
        $deployItem = { param($items) @($items | Where-Object { $_ -like 'Deploy unmanaged package:*' })[0] }
        $serviceAccountItem = { param($items) @($items | Where-Object { $_ -like 'Service account config key:*' })[0] }
        $codeAppsItem = { param($items) @($items | Where-Object { $_ -like 'Code app paths:*' })[0] }
        $publishItem = { param($items) @($items | Where-Object { $_ -like 'Code app publish method:*' })[0] }
        $checkItem = { param($items) @($items | Where-Object { $_ -like 'Solution check override:*' })[0] }
        $checkEnabledItem = { param($items) @($items | Where-Object { $_ -like 'Enabled:*' })[0] }
        $selectOneSolution = { param($items) @($items | Where-Object { $_ -like '1. One (one) -*' })[0] }
        foreach ($answer in @(
                $selectOneSolution
                'Advanced settings'
                $deployItem
                'Deploy the unmanaged package'
                $serviceAccountItem
                'Enter a configuration key'
                $codeAppsItem
                'Add or edit code app paths: none'
                $publishItem
                'Use PAC code push after import'
                $checkItem
                $checkEnabledItem
                'Disabled'
                'Done'
                'Done'
                'Done'
                'Done'
            )) { $script:menuAnswers.Enqueue($answer) }
        foreach ($answer in @('PortalServiceAccount', 'code-apps/portal')) { $script:textAnswers.Enqueue($answer) }

        $selected = @(Select-OrderedSolution `
                -AvailableSolutions @($solution) `
                -InitiallySelectedSolutions @($solution) `
                -SolutionSettings $settings `
                -RepositoryRoot $TestDrive)

        $selected.Count | Should -Be 1
        $settings['one'].deployUnmanaged | Should -BeTrue
        $settings['one'].serviceAccountUpnConfigKey | Should -Be PortalServiceAccount
        $settings['one'].codeApps | Should -Be @('code-apps/portal')
        $settings['one'].codeAppPublishMethod | Should -Be pac
        $settings['one'].solutionCheck.enabled | Should -BeFalse
        $script:menuAnswers.Count | Should -Be 0
        $script:textAnswers.Count | Should -Be 0
    }

    It 'edits, validates and resets global checker settings' {
        $thresholdItem = { param($items) @($items | Where-Object { $_ -like 'Fail threshold:*' })[0] }
        $excludedItem = { param($items) @($items | Where-Object { $_ -like 'Excluded files:*' })[0] }
        $parallelItem = { param($items) @($items | Where-Object { $_ -like 'Max parallel:*' })[0] }
        $geoItem = { param($items) @($items | Where-Object { $_ -like 'Geography:*' })[0] }
        foreach ($answer in @(
                $thresholdItem
                'High'
                $excludedItem
                'Edit excluded file patterns'
                $parallelItem
                $geoItem
                'Done'
            )) { $script:menuAnswers.Enqueue($answer) }
        foreach ($answer in @('CanvasApps/**/*.msapp, WebResources/**/*.png', '8', 'UnitedStates')) { $script:textAnswers.Enqueue($answer) }

        $result = Invoke-SetupSolutionCheckerSettingsEditor -InitialSettings @{ enabled = $true } -Scope Global

        $result.enabled | Should -BeTrue
        $result.failThreshold | Should -Be 'High'
        $result.excludedFiles | Should -Be @('CanvasApps/**/*.msapp', 'WebResources/**/*.png')
        $result.maxParallel | Should -Be 8
        Should -Invoke Read-TextWithDefault -Times 3 -Exactly
        $script:menuAnswers.Count | Should -Be 0
        $script:textAnswers.Count | Should -Be 0

        foreach ($answer in @('Reset to shipped defaults', 'Done')) { $script:menuAnswers.Enqueue($answer) }
        $reset = Invoke-SetupSolutionCheckerSettingsEditor -InitialSettings $result -Scope Global
        @($reset.Keys).Count | Should -Be 0
        $script:menuAnswers.Count | Should -Be 0
    }

    It 'edits a partial per-solution checker override and restores inheritance' {
        $enabledItem = { param($items) @($items | Where-Object { $_ -like 'Enabled:*' })[0] }
        $thresholdItem = { param($items) @($items | Where-Object { $_ -like 'Fail threshold:*' })[0] }
        $overridesItem = { param($items) @($items | Where-Object { $_ -like 'Rule level overrides:*' })[0] }
        foreach ($answer in @(
                $enabledItem
                'Use the global value'
                $thresholdItem
                'High'
                $overridesItem
                'Edit rule level overrides'
                'Done'
            )) { $script:menuAnswers.Enqueue($answer) }
        $script:textAnswers.Enqueue("@(@{ Id = 'meta-remove-dup-reg'; OverrideLevel = 'Medium' })")

        $result = Invoke-SetupSolutionCheckerSettingsEditor -InitialSettings @{ enabled = $false } -Scope Solution

        $result.Contains('enabled') | Should -BeFalse
        $result.failThreshold | Should -Be 'High'
        @($result.ruleLevelOverride).Count | Should -Be 1
        $result.ruleLevelOverride[0].Id | Should -Be 'meta-remove-dup-reg'
        $script:menuAnswers.Count | Should -Be 0
        $script:textAnswers.Count | Should -Be 0
    }

    It 'keeps the previous checker value when a typed setting is invalid' {
        $parallelItem = { param($items) @($items | Where-Object { $_ -like 'Max parallel:*' })[0] }
        foreach ($answer in @($parallelItem, 'Done')) { $script:menuAnswers.Enqueue($answer) }
        $script:textAnswers.Enqueue('99')

        $result = Invoke-SetupSolutionCheckerSettingsEditor -InitialSettings @{ maxParallel = 3 } -Scope Global

        $result.maxParallel | Should -Be 3
        $script:menuAnswers.Count | Should -Be 0
        $script:textAnswers.Count | Should -Be 0
    }

    It 'opens a solution subitem from existing selection state without rediscovery' {
        $solution = [pscustomobject]@{ friendlyname = 'One'; uniquename = 'one'; solutionid = '11111111-1111-1111-1111-111111111111' }
        $solutionData = [pscustomobject]@{
            Solutions       = @(@{ name = 'one'; serviceAccountUpnConfigKey = 'OneUpn'; customSetting = 'keep' })
            SolutionRecords = @($solution)
            EnvironmentUrl  = 'https://dev.example.com'
        }
        foreach ($answer in @(
                'Advanced settings'
                'Service account config key: OneUpn'
                'Use the default service account'
                'Done'
                'Done'
            )) { $script:menuAnswers.Enqueue($answer) }

        Invoke-SetupSolutionSubItemAction `
            -SolutionData $solutionData `
            -SolutionName one `
            -RepositoryRoot $TestDrive | Should -BeTrue

        $solutionData.Solutions.Count | Should -Be 1
        $solutionData.Solutions[0].name | Should -Be one
        $solutionData.Solutions[0].customSetting | Should -Be keep
        $solutionData.Solutions[0].serviceAccountUpnConfigKey | Should -BeNullOrEmpty
        $solutionData.Solutions[0]._friendlyName | Should -Be One
        $solutionData.SolutionRecords[0] | Should -Be $solution
        $script:menuAnswers.Count | Should -Be 0
    }

    It 'falls back to discovery when a solution subitem has no completed selection' {
        Invoke-SetupSolutionSubItemAction -SolutionData $null -SolutionName one -RepositoryRoot $TestDrive |
            Should -BeFalse
        Invoke-SetupSolutionSubItemAction `
            -SolutionData ([pscustomobject]@{ Solutions = @(); SolutionRecords = @() }) `
            -SolutionName one `
            -RepositoryRoot $TestDrive | Should -BeFalse
    }

    It 'validates Code App project files and repository containment' {
        $projectPath = Join-Path $TestDrive 'apps/Portal'
        New-Item -ItemType Directory -Path $projectPath -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $projectPath 'package.json') -Value '{}'
        Set-Content -LiteralPath (Join-Path $projectPath 'package-lock.json') -Value '{}'
        Set-Content -LiteralPath (Join-Path $projectPath 'power.config.json') -Value '{}'

        Assert-SetupSolutionCodeApp -CodeAppPath 'apps/Portal' -RepositoryRoot $TestDrive | Should -Be apps/Portal
        { Assert-SetupSolutionCodeApp -CodeAppPath '../outside' -RepositoryRoot $TestDrive } | Should -Throw '*remain inside*'
        { Assert-SetupSolutionCodeApp -CodeAppPath 'apps/Missing' -RepositoryRoot $TestDrive } | Should -Throw '*does not exist*'
        Remove-Item -LiteralPath (Join-Path $projectPath 'package-lock.json')
        { Assert-SetupSolutionCodeApp -CodeAppPath 'apps/Portal' -RepositoryRoot $TestDrive } | Should -Throw '*package-lock*'
    }

    It 'rejects invalid Code App paths without changing the configured solution' {
        $solution = [pscustomobject]@{ friendlyname = 'One'; uniquename = 'one' }
        $settings = @{ one = @{ name = 'one'; codeApps = @('code-apps/existing') } }
        $selectOneSolution = { param($items) @($items | Where-Object { $_ -like '1. One (one) -*' })[0] }
        $codeAppsItem = { param($items) @($items | Where-Object { $_ -like 'Code app paths:*' })[0] }
        $editCodeAppsItem = { param($items) @($items | Where-Object { $_ -like 'Add or edit code app paths:*' })[0] }
        foreach ($answer in @(
                $selectOneSolution
                'Advanced settings'
                $codeAppsItem
                $editCodeAppsItem
                'Done'
                'Done'
                'Done'
            )) { $script:menuAnswers.Enqueue($answer) }
        $script:textAnswers.Enqueue('code-apps/missing')

        $null = Select-OrderedSolution `
            -AvailableSolutions @($solution) `
            -InitiallySelectedSolutions @($solution) `
            -SolutionSettings $settings `
            -RepositoryRoot $TestDrive

        $settings['one'].codeApps | Should -Be @('code-apps/existing')
    }

    It 'preserves code site entry objects and dependsOn across path edits' {
        foreach ($siteName in @('sites/portal', 'sites/other', 'sites/renamed', 'sites/new')) {
            $sitePath = Join-Path $TestDrive $siteName
            New-Item -ItemType Directory -Path $sitePath -Force | Out-Null
            Set-Content -LiteralPath (Join-Path $sitePath 'package.json') -Value '{}'
            Set-Content -LiteralPath (Join-Path $sitePath 'package-lock.json') -Value '{}'
            Set-Content -LiteralPath (Join-Path $sitePath 'powerpages.config.json') -Value '{}'
        }
        $solution = [pscustomobject]@{ friendlyname = 'One'; uniquename = 'one' }
        $codeSitesItem = { param($items) @($items | Where-Object { $_ -like 'Code site paths:*' })[0] }
        $editCodeSitesItem = { param($items) @($items | Where-Object { $_ -like 'Add or edit code site paths:*' })[0] }
        $editCodeSites = {
            param($paths)
            foreach ($answer in @($codeSitesItem, $editCodeSitesItem, 'Done')) { $script:menuAnswers.Enqueue($answer) }
            $script:textAnswers.Enqueue($paths)
        }
        $settings = @{ one = @{
                name      = 'one'
                codeSites = @(
                    @{ path = 'sites/portal'; dependsOn = @('phase:customizationsPublished') }
                    'sites/other'
                )
            }
        }

        & $editCodeSites 'sites/portal, sites/other'
        Invoke-SetupSolutionAdvancedSettings -Solution $solution -SolutionSettings $settings -RepositoryRoot $TestDrive -HelpDocRelativePath 'docs/config/alm-config.md' -HelpRef stable

        $settings['one'].codeSites[0] | Should -BeOfType [System.Collections.IDictionary]
        $settings['one'].codeSites[0]['path'] | Should -Be 'sites/portal'
        $settings['one'].codeSites[0]['dependsOn'] | Should -Be @('phase:customizationsPublished')
        $settings['one'].codeSites[1] | Should -Be 'sites/other'

        & $editCodeSites 'sites\portal\, sites/other'
        Invoke-SetupSolutionAdvancedSettings -Solution $solution -SolutionSettings $settings -RepositoryRoot $TestDrive -HelpDocRelativePath 'docs/config/alm-config.md' -HelpRef stable

        $settings['one'].codeSites[0] | Should -BeOfType [System.Collections.IDictionary]
        $settings['one'].codeSites[0]['path'] | Should -Be 'sites/portal'
        $settings['one'].codeSites[0]['dependsOn'] | Should -Be @('phase:customizationsPublished')

        $renameSettings = @{ one = @{
                name      = 'one'
                codeSites = @(@{ path = 'sites/portal'; dependsOn = @('phase:customizationsPublished') })
            }
        }
        & $editCodeSites 'sites/renamed'
        Invoke-SetupSolutionAdvancedSettings -Solution $solution -SolutionSettings $renameSettings -RepositoryRoot $TestDrive -HelpDocRelativePath 'docs/config/alm-config.md' -HelpRef stable

        $renameSettings['one'].codeSites.Count | Should -Be 1
        $renameSettings['one'].codeSites[0] | Should -BeOfType [System.Collections.IDictionary]
        $renameSettings['one'].codeSites[0]['path'] | Should -Be 'sites/renamed'
        $renameSettings['one'].codeSites[0]['dependsOn'] | Should -Be @('phase:customizationsPublished')

        & $editCodeSites 'sites/renamed, sites/new'
        Invoke-SetupSolutionAdvancedSettings -Solution $solution -SolutionSettings $renameSettings -RepositoryRoot $TestDrive -HelpDocRelativePath 'docs/config/alm-config.md' -HelpRef stable

        $renameSettings['one'].codeSites.Count | Should -Be 2
        $renameSettings['one'].codeSites[0] | Should -BeOfType [System.Collections.IDictionary]
        $renameSettings['one'].codeSites[0]['dependsOn'] | Should -Be @('phase:customizationsPublished')
        $renameSettings['one'].codeSites[1] | Should -Be 'sites/new'

        & $editCodeSites 'sites/portal'
        Invoke-SetupSolutionAdvancedSettings -Solution $solution -SolutionSettings $settings -RepositoryRoot $TestDrive -HelpDocRelativePath 'docs/config/alm-config.md' -HelpRef stable

        $settings['one'].codeSites.Count | Should -Be 1
        $settings['one'].codeSites[0] | Should -BeOfType [System.Collections.IDictionary]
        $settings['one'].codeSites[0]['path'] | Should -Be 'sites/portal'
        $settings['one'].codeSites[0]['dependsOn'] | Should -Be @('phase:customizationsPublished')
        $script:menuAnswers.Count | Should -Be 0
        $script:textAnswers.Count | Should -Be 0
    }

    It 'clears an existing solution selection' {
        foreach ($answer in @('Clear list', 'Done')) { $script:menuAnswers.Enqueue($answer) }
        $solution = [pscustomobject]@{ friendlyname = 'One'; uniquename = 'one' }
        @(Select-OrderedSolution -AvailableSolutions @($solution) -InitiallySelectedSolutions @($solution)).Count | Should -Be 0
    }

    It 'starts at the add solution picker when a subitem requests it' {
        foreach ($answer in @('One (one)', 'Done')) { $script:menuAnswers.Enqueue($answer) }
        $solutions = @(
            [pscustomobject]@{ friendlyname = 'One'; uniquename = 'one' }
            [pscustomobject]@{ friendlyname = 'Two'; uniquename = 'two' }
        )

        $selected = @(Select-OrderedSolution -AvailableSolutions $solutions -InitialAction Add)

        $selected.Count | Should -Be 1
        $selected[0].uniquename | Should -Be 'one'
        $script:menuAnswers.Count | Should -Be 0
    }

    It 'renders selected solutions as editable rows in the menu table' {
        Mock Get-SetupWebHost { [pscustomobject]@{ Active = $true } }
        Mock Write-Section {}
        Mock Write-Host {}
        $script:SetupWebPendingBlocks = @()
        $script:menuAnswers.Enqueue('Done')
        $solution = [pscustomobject]@{ friendlyname = 'One'; uniquename = 'one' }

        $selected = @(Select-OrderedSolution -AvailableSolutions @($solution) -InitiallySelectedSolutions @($solution))

        $selected.Count | Should -Be 1
        $solutionTable = @($script:menuSections | Where-Object { $_.Title -eq 'Selected solutions (dependency order)' })[0]
        $solutionTable.Columns | Should -Be @('#', 'Solution', 'Advanced settings')
        $solutionTable.Rows[0].Cells | Should -Be @(
            '1'
            'One (one)'
            'managed; service account: default; code apps: 0; code sites: 0; publish: solution; managed identities: 0; check: default; unmanaged cleanup: Remove'
        )
        $solutionTable.Rows[0].Actions.Name | Should -Contain 'Remove'
        @(Get-SetupWebContentQueue).Count | Should -Be 0
    }

    It 'initializes both supported bootstrap branch strategies and calls environment editors' -ForEach @(
        @{ Strategy = 'main only (recommended simple option)'; ExpectedBranches = @('main') }
        @{ Strategy = 'main + develop (required for environments that enforce PRs)'; ExpectedBranches = @('main', 'develop') }
    ) {
        $script:menuAnswers.Enqueue($Strategy)
        $script:menuAnswers.Enqueue('Done')
        $result = @(Select-BranchEnvironmentMapping -InitialBranchMappings @() -BranchOnly -IsNewRepository -EditDevEnvironmentScriptBlock {
            param($allMappings, $mapping)
            $allMappings.Count | Should -Be $ExpectedBranches.Count
            [pscustomobject]@{ ShortName = "Dev-$($mapping.BranchName)" }
        } -EditDeploymentEnvironmentsScriptBlock {
            param($allMappings, $mapping)
            $allMappings.Count | Should -Be $ExpectedBranches.Count
            [pscustomobject]@{ ShortName = "Target-$($mapping.BranchName)"; Url = "https://$($mapping.BranchName).example.com" }
        })
        @($result.BranchName) | Should -Be $ExpectedBranches
        foreach ($mapping in $result) {
            $mapping.DevEnvironmentConfiguration.ShortName | Should -Be "Dev-$($mapping.BranchName)"
            $mapping.Environments[0].ShortName | Should -Be "Target-$($mapping.BranchName)"
        }
    }

    It 'skips branch-strategy selection for an existing repository' {
        $script:menuAnswers.Enqueue('Done')
        $initial = [pscustomobject]@{ BranchName = 'main'; Environments = @() }

        $result = @(Select-BranchEnvironmentMapping -InitialBranchMappings @($initial) -BranchOnly)

        @($result.BranchName) | Should -Be @('main')
        $script:menuAnswers.Count | Should -Be 0
    }

    It 'skips branch-strategy selection when a new repository already has mappings' {
        $script:menuAnswers.Enqueue('Done')
        $initial = [pscustomobject]@{ BranchName = 'main'; Environments = @() }

        $result = @(Select-BranchEnvironmentMapping -InitialBranchMappings @($initial) -BranchOnly -IsNewRepository)

        @($result.BranchName) | Should -Be @('main')
        $script:menuAnswers.Count | Should -Be 0
    }

    It 'does not prompt for another branch after bootstrapping a new-repository add-branch action' {
        Mock Read-TextWithDefault { throw 'Unexpected extra branch-name prompt.' }
        $script:menuAnswers.Enqueue('main only (recommended simple option)')

        $result = @(Select-BranchEnvironmentMapping `
            -InitialBranchMappings @() `
            -BranchOnly `
            -IsNewRepository `
            -InitialEditTarget ([pscustomobject]@{ Kind = 'AddBranch' }))

        @($result.BranchName) | Should -Be @('main')
        $script:menuAnswers.Count | Should -Be 0
        Should -Invoke Read-TextWithDefault -Times 0 -Exactly
    }

    It 'reports branch validation through browser output and accepts a corrected name' {
        Mock Get-SetupWebHost { [pscustomobject]@{ Active = $true } }
        Mock Show-BranchEnvironmentMappingTable {}
        Mock Write-Host {}
        $script:menuAnswers.Enqueue('Add a branch mapping')
        $script:menuAnswers.Enqueue('Done')
        $script:textAnswers.Enqueue('   ')
        $script:textAnswers.Enqueue('release')

        $result = @(Select-BranchEnvironmentMapping -InitialBranchMappings @() -BranchOnly)

        $result.Count | Should -Be 1
        $result[0].BranchName | Should -Be 'release'
        Should -Invoke Write-Host -Times 1 -Exactly -ParameterFilter {
            $Object -eq 'Branch name is required.'
        }
    }

    It 'adds a branch directly from a setup subitem' {
        $script:textAnswers.Enqueue('release')

        $result = @(Select-BranchEnvironmentMapping `
            -InitialBranchMappings @() `
            -BranchOnly `
            -InitialEditTarget ([pscustomobject]@{ Kind = 'AddBranch' }))

        @($result.BranchName) | Should -Be @('release')
        $script:menuAnswers.Count | Should -Be 0
    }

    It 'adds a deployment environment directly from a setup subitem' {
        $initial = [pscustomobject]@{ BranchName = 'main'; Environments = @() }
        $script:deploymentMode = ''
        $addEnvironment = {
            $script:deploymentMode = [string]$args[3]
            @([pscustomobject]@{ ShortName = 'QA'; FriendlyName = 'Quality'; Url = 'https://qa.example.com' })
        }

        $result = @(Select-BranchEnvironmentMapping `
            -InitialBranchMappings @($initial) `
            -BranchOnly `
            -EditDeploymentEnvironmentsScriptBlock $addEnvironment `
            -InitialEditTarget ([pscustomobject]@{ Kind = 'AddDeploymentEnvironment'; BranchName = 'main' }))

        $script:deploymentMode | Should -Be 'Add'
        $result[0].Environments[0].ShortName | Should -Be 'QA'
        $script:menuAnswers.Count | Should -Be 0
    }

    It 'starts at the add callback when a deployment subitem requests it' {
        Mock Read-YesNo { $false }
        $script:addCalls = 0
        $result = @(Select-ConfiguredDeploymentEnvironment `
            -InitialEnvironments @() `
            -InitialAddEnvironment `
            -AddEnvironmentScriptBlock {
                $script:addCalls++
                [pscustomobject]@{ ShortName = 'TEST'; FriendlyName = 'Test'; Url = 'https://test.example.com' }
            })

        $result[0].ShortName | Should -Be 'TEST'
        $result[0].ScheduledAnalysisEnabled | Should -BeFalse
        $script:addCalls | Should -Be 1
    }

    It 'prompts for scheduled analysis and keeps the selected environment flag' {
        Mock Read-YesNo { $true }
        $script:menuAnswers.Enqueue('Done')
        $environment = [pscustomobject]@{
            ShortName = 'TEST'
            FriendlyName = 'Test'
            Url = 'https://test.example.com'
            Credentials = $null
        }

        $result = @(Select-ConfiguredDeploymentEnvironment `
            -InitialEnvironments @($environment) `
            -AddEnvironmentScriptBlock { throw 'The environment list should not change.' })

        $result[0].ScheduledAnalysisEnabled | Should -BeTrue
        Should -Invoke Read-YesNo -Times 1 -Exactly -ParameterFilter {
            $Prompt -eq "Include 'TEST' in scheduled COMPARE runs?" -and $DefaultNo
        }
    }

    It 'does not prompt or update scheduled analysis settings when WhatIf is requested' {
        Mock Read-YesNo { throw 'WhatIf must skip the scheduled analysis prompt.' }
        $environment = [pscustomobject]@{ ShortName = 'TEST' }

        $result = @(Set-DeploymentEnvironmentScheduledAnalysis `
            -EnvironmentConfigurations @($environment) `
            -WhatIf)

        [object]::ReferenceEquals($result[0], $environment) | Should -BeTrue
        $environment.PSObject.Properties.Name | Should -Not -Contain 'ScheduledAnalysisEnabled'
        Should -Invoke Read-YesNo -Times 0 -Exactly
    }

    It 'shows branches and environments in a nested menu with branch actions' {
        $initial = @(
            [pscustomobject]@{ BranchName = 'main'; Environments = @() }
            [pscustomobject]@{
                BranchName = 'develop'
                DevEnvironmentConfiguration = [pscustomobject]@{ ShortName = 'Dev-develop' }
                Environments = @([pscustomobject]@{ ShortName = 'PROD' })
                BuildValidationEnabled = $true
                BuildValidationEnvironmentName = 'Build-develop'
                BuildValidationBaselineRelease = 'stable'
            }
        )
        $script:branchMenuItems = @()
        $script:branchMenuSections = @()
        Mock Select-FromMenu {
            $script:branchMenuItems = @($Items)
            $script:branchMenuSections = @($MenuSections)
            [array]::IndexOf($Items, 'Done')
        }
        Mock Show-BranchEnvironmentMappingTable {
            $script:branchSummaryMappings = @($BranchMappings)
        }

        $result = @(Select-BranchEnvironmentMapping `
            -InitialBranchMappings $initial `
            -BranchOnly `
            -EditDevEnvironmentScriptBlock {} `
            -EditDeploymentEnvironmentsScriptBlock {} `
            -EditBuildValidationScriptBlock {})

        @($result.BranchName) | Should -Be @('main', 'develop')
        $script:branchMenuSections[0].Title | Should -Be 'Add'
        $script:branchMenuSections[0].IsAction | Should -BeTrue
        $branchTree = @($script:branchMenuSections | Where-Object { $_.Title -eq 'Branches and environments' })[0]
        $branchTree.Layout | Should -Be 'Tree'
        $branchTree.Rows[0].Depth | Should -Be 1
        $branchTree.Rows[0].Icon | Should -Be 'branch'
        $script:branchMenuItems[$branchTree.StartIndex] | Should -Be 'main'
        $treeLabels = @(
            for ($treeIndex = $branchTree.StartIndex; $treeIndex -lt ($branchTree.StartIndex + $branchTree.ItemCount); $treeIndex++) {
                $script:branchMenuItems[$treeIndex]
            }
        )
        @($treeLabels | Where-Object { $_ -like 'DEV: Dev-develop*' }).Count | Should -Be 1
        @($treeLabels | Where-Object { $_ -like 'Deployment: PROD*' }).Count | Should -Be 1
        @($treeLabels | Where-Object { $_ -like 'BUILD validation: Build-develop*' }).Count | Should -Be 1
        @($branchTree.Rows | Where-Object { $_.Depth -eq 2 }).Count | Should -BeGreaterThan 0
        $devMenuIndex = -1
        for ($treeIndex = $branchTree.StartIndex; $treeIndex -lt ($branchTree.StartIndex + $branchTree.ItemCount); $treeIndex++) {
            if ($script:branchMenuItems[$treeIndex] -like 'DEV: Dev-develop*') {
                $devMenuIndex = $treeIndex
                break
            }
        }
        $branchTree.Rows[$devMenuIndex - $branchTree.StartIndex].ConsoleLabel | Should -Be 'DEV: Dev-develop'
        $script:branchMenuSections[-1].Title | Should -Be 'More options'
        $script:branchMenuSections[-1].IsAction | Should -BeTrue
        $script:branchMenuItems[0] | Should -Be 'Add a branch mapping'
        $script:branchMenuItems[-1] | Should -Be 'Done'
        $developBranchIndex = [array]::IndexOf($script:branchMenuItems, 'develop')
        $branchTree.Rows[$developBranchIndex - $branchTree.StartIndex].Actions.Name | Should -Contain 'Remove'
        Should -Invoke Show-BranchEnvironmentMappingTable -Times 0 -Exactly
    }

    It 'hides branch environment targets when their edit callbacks are unavailable' {
        $script:branchMenuItems = @()
        $script:branchMenuSections = @()
        Mock Select-FromMenu {
            $script:branchMenuItems = @($Items)
            $script:branchMenuSections = @($MenuSections)
            [array]::IndexOf($Items, 'Done')
        }
        Mock Show-BranchEnvironmentMappingTable {}

        $result = @(Select-BranchEnvironmentMapping `
            -InitialBranchMappings @(
                [pscustomobject]@{
                    BranchName = 'main'
                    DevEnvironmentConfiguration = [pscustomobject]@{ ShortName = 'Dev-main' }
                    BuildValidationEnabled = $true
                    BuildValidationEnvironmentConfiguration = [pscustomobject]@{ ShortName = 'Build-main' }
                    Environments = @([pscustomobject]@{ ShortName = 'TEST' })
                }
            ) `
            -BranchOnly)

        $result.BranchName | Should -Be 'main'
        $script:branchMenuItems | Should -Be @('Add a branch mapping', 'main', 'Done')
        $branchTree = @($script:branchMenuSections | Where-Object { $_.Title -eq 'Branches and environments' })[0]
        $branchTree.ItemCount | Should -Be 1
        $branchTree.Rows[0].Depth | Should -Be 1
    }

    It 'loads saved runtime requirements and refreshes them when the solution or DEV environment changes' {
        $runtimeValueDiscoveryUrls = [System.Collections.Generic.List[string]]::new()
        $solutionData = [pscustomobject]@{
            Solutions = @([pscustomobject]@{ name = 'Example' })
        }
        $development = [pscustomobject]@{
            ShortName = 'Dev-main'
            FriendlyName = 'Development'
            Url = 'https://dev.example.invalid'
            DataverseRuntimeValues = @{}
        }
        $branch = [pscustomobject]@{
            BranchName = 'main'
            DevEnvironmentConfiguration = $development
        }
        $discoverSolutions = {
            param($branchState, $environmentConfiguration)
            $null = $branchState
            $runtimeValueDiscoveryUrls.Add([string]$environmentConfiguration.Url)
            [pscustomobject]@{
                HasEligibleSolutions = $true
                AvailableSolutions = @(
                    [pscustomobject]@{ uniquename = 'Example'; solutionid = 'example-id' }
                    [pscustomobject]@{ uniquename = 'Second'; solutionid = 'second-id' }
                )
                Connection = [pscustomobject]@{ ConnectedOrgFriendlyName = 'Development' }
                EnvironmentUrl = ([string]$environmentConfiguration.Url).TrimEnd('/')
                EnvironmentFriendlyName = [string]$environmentConfiguration.FriendlyName
            }
        }.GetNewClosure()
        $bindingOverrides = Get-Variable -Name SetupCommandBindingOverrides -Scope Global -ValueOnly
        $bindingOverrides['Get-SetupDataverseRuntimeValueRequirement'] = {
            param($Connection, $SolutionRecords)
            $null = $Connection
            @($SolutionRecords | ForEach-Object {
                [pscustomobject]@{
                    RuntimeName = "DataverseEnvVar_$($_.uniquename)"
                    HasDefaultValue = $false
                }
            })
        }

        $warning = Update-SetupDataverseRuntimeValueRequirementState `
            -SolutionData $solutionData `
            -BranchStates @($branch) `
            -DiscoverSolutionsScriptBlock $discoverSolutions

        $warning | Should -Be ''
        $solutionData.RuntimeValueRequirements.RuntimeName | Should -Be @('DataverseEnvVar_Example')
        (Get-SetupBranchMenuItem -BranchStates @($branch) -DataverseRuntimeValueRequirements $solutionData.RuntimeValueRequirements |
            Where-Object { $_.Target.Kind -eq 'DataverseRuntimeValues' }).Label |
            Should -Be 'Environment values: action needed (1 missing: DataverseEnvVar_Example)'

        $null = Update-SetupDataverseRuntimeValueRequirementState `
            -SolutionData $solutionData `
            -BranchStates @($branch) `
            -DiscoverSolutionsScriptBlock $discoverSolutions
        $runtimeValueDiscoveryUrls.Count | Should -Be 1

        $solutionData.Solutions = @([pscustomobject]@{ name = 'Second' })
        $null = Update-SetupDataverseRuntimeValueRequirementState `
            -SolutionData $solutionData `
            -BranchStates @($branch) `
            -DiscoverSolutionsScriptBlock $discoverSolutions
        $solutionData.RuntimeValueRequirements.RuntimeName | Should -Be @('DataverseEnvVar_Second')
        $runtimeValueDiscoveryUrls.Count | Should -Be 2

        $development.Url = 'https://next-dev.example.invalid'
        $null = Update-SetupDataverseRuntimeValueRequirementState `
            -SolutionData $solutionData `
            -BranchStates @($branch) `
            -DiscoverSolutionsScriptBlock $discoverSolutions
        @($runtimeValueDiscoveryUrls) | Should -Be @(
            'https://dev.example.invalid'
            'https://dev.example.invalid'
            'https://next-dev.example.invalid'
        )
    }

    It 'warns when saved solutions cannot be assessed from any configured DEV environment' {
        $solutionData = [pscustomobject]@{
            Solutions = @([pscustomobject]@{ name = 'SavedSolution' })
        }
        $branch = [pscustomobject]@{
            BranchName = 'main'
            DevEnvironmentConfiguration = [pscustomobject]@{
                ShortName = 'Dev-main'
                Url = 'https://dev.example.invalid'
            }
        }
        $discoverSolutions = {
            param($branchState, $environmentConfiguration)
            $null = @($branchState, $environmentConfiguration)
            [pscustomobject]@{
                HasEligibleSolutions = $true
                AvailableSolutions = @([pscustomobject]@{ uniquename = 'OtherSolution'; solutionid = 'other-id' })
                Connection = [pscustomobject]@{ ConnectedOrgFriendlyName = 'Development' }
                EnvironmentUrl = 'https://dev.example.invalid'
            }
        }

        $warning = Update-SetupDataverseRuntimeValueRequirementState `
            -SolutionData $solutionData `
            -BranchStates @($branch) `
            -DiscoverSolutionsScriptBlock $discoverSolutions

        $warning | Should -Match '^\[ALM-033\]'
        $warning | Should -Match 'Environment values for solution\(s\)'
        $warning | Should -Match 'SavedSolution'
        @($solutionData.RuntimeValueRequirements).Count | Should -Be 0
        $suppressedWarning = Update-SetupDataverseRuntimeValueRequirementState `
            -SolutionData $solutionData `
            -BranchStates @($branch) `
            -DiscoverSolutionsScriptBlock $discoverSolutions `
            -Suppressions @(@{ id = 'ALM-033'; scope = 'global'; reason = 'Accepted runtime assessment gap.' })
        $suppressedWarning | Should -Be ''
        $solutionData.RuntimeValueRequirementsWarning | Should -Be ''
    }

    It 'shows per-environment Dataverse values and keeps missing requirements in the warning' {
        $requirements = @(
            [pscustomobject]@{
                Kind = 'Connection reference'
                RuntimeName = 'DataverseConnRef_contoso_sharedsharepointonline'
                DisplayName = 'SharePoint'
                IsSensitive = $false
                HasDefaultValue = $false
            }
            [pscustomobject]@{
                Kind = 'Environment variable'
                RuntimeName = 'DataverseEnvVar_contoso_APIEndpoint'
                DisplayName = 'API endpoint'
                IsSensitive = $false
                HasDefaultValue = $true
            }
            [pscustomobject]@{
                Kind = 'Environment variable'
                RuntimeName = 'DataverseEnvVar_contoso_APIKey'
                DisplayName = 'API key'
                IsSensitive = $true
                HasDefaultValue = $false
            }
        )
        $development = [pscustomobject]@{
            ShortName = 'Dev-main'
            Url = 'https://dev.example.invalid'
            DataverseRuntimeValues = @{}
        }
        $production = [pscustomobject]@{
            ShortName = 'PROD'
            Url = 'https://prod.example.invalid'
            DataverseRuntimeValues = @{
                DataverseConnRef_contoso_sharedsharepointonline = [pscustomobject]@{
                    Value = '00000000-0000-0000-0000-000000000001'
                    IsConfigured = $true
                    IsSensitive = $false
                }
            }
        }
        $branch = [pscustomobject]@{
            BranchName = 'main'
            DevEnvironmentConfiguration = $development
            BuildValidationEnabled = $false
            Environments = @($production)
        }

        $menuItems = @(Get-SetupBranchMenuItem -BranchStates @($branch) -DataverseRuntimeValueRequirements $requirements)
        $runtimeItems = @($menuItems | Where-Object { $_.Target.Kind -eq 'DataverseRuntimeValues' })
        $runtimeItems.Count | Should -Be 2
        $runtimeItems[0].Label | Should -Be 'Environment values: action needed (2 missing: DataverseConnRef_contoso_sharedsharepointonline, DataverseEnvVar_contoso_APIKey)'
        $runtimeItems[0].Depth | Should -Be 3
        $runtimeItems[0].Icon | Should -Be 'warning'
        $runtimeItems[0].Target.EnvironmentKind | Should -Be 'Dev'
        $runtimeItems[1].Label | Should -Be 'Environment values: action needed (1 missing: DataverseEnvVar_contoso_APIKey)'
        $runtimeItems[1].Icon | Should -Be 'warning'
        $runtimeItems[1].Target.EnvironmentKind | Should -Be 'Deployment'

        $warning = Get-SetupDataverseRuntimeValueWarning -BranchStates @($branch) -Requirements $requirements
        $warning | Should -Match 'Required environment values are missing'
        $warning | Should -Match 'Dev-main: DataverseConnRef_contoso_sharedsharepointonline, DataverseEnvVar_contoso_APIKey'
        $warning | Should -Match 'PROD: DataverseEnvVar_contoso_APIKey'

        foreach ($environment in @($development, $production)) {
            Update-SetupDataverseRuntimeValueState -EnvironmentConfiguration $environment -RuntimeName 'DataverseConnRef_contoso_sharedsharepointonline' -Value '00000000-0000-0000-0000-000000000001' -IsConfigured:$true -IsSensitive:$false
            Update-SetupDataverseRuntimeValueState -EnvironmentConfiguration $environment -RuntimeName 'DataverseEnvVar_contoso_APIKey' -Value 'example-secret-value' -IsConfigured:$true -IsSensitive:$true
        }

        Get-SetupDataverseRuntimeValueWarning -BranchStates @($branch) -Requirements $requirements | Should -Be ''
        $configuredRuntimeItems = @(
            Get-SetupBranchMenuItem -BranchStates @($branch) -DataverseRuntimeValueRequirements $requirements |
                Where-Object { $_.Target.Kind -eq 'DataverseRuntimeValues' }
        )
        $configuredRuntimeItems | ForEach-Object {
            $_.Label | Should -Be 'Environment values: configured'
            $_.Icon | Should -Be 'runtimevalues'
        }
    }

    It 'stores sensitive runtime values separately from ordinary provider variables' {
        $environment = [pscustomobject]@{ ShortName = 'PROD' }
        Update-SetupDataverseRuntimeValueState `
            -EnvironmentConfiguration $environment `
            -RuntimeName 'DataverseConnRef_contoso_sharedsharepointonline' `
            -Value '00000000-0000-0000-0000-000000000001' `
            -IsConfigured:$true `
            -IsSensitive:$false
        Update-SetupDataverseRuntimeValueState `
            -EnvironmentConfiguration $environment `
            -RuntimeName 'DataverseEnvVar_contoso_APIKey' `
            -Value 'example-secret-value' `
            -IsConfigured:$true `
            -IsSensitive:$true

        $writeSet = Get-SetupDataverseRuntimeValueWriteSet -EnvironmentConfiguration $environment

        $writeSet.Variables['DataverseConnRef_contoso_sharedsharepointonline'] | Should -Be '00000000-0000-0000-0000-000000000001'
        $writeSet.Variables.ContainsKey('DataverseEnvVar_contoso_APIKey') | Should -BeFalse
        $writeSet.SecretVariables['DataverseEnvVar_contoso_APIKey'] | Should -Be 'example-secret-value'
        $writeSet.SensitiveVariableNames | Should -Contain 'DataverseEnvVar_contoso_APIKey'
        $writeSet.VariablesToDelete | Should -BeNullOrEmpty
    }

    It 'clones runtime-value state when copying it to an environment with the same URL' {
        $source = [pscustomobject]@{
            Url = 'https://test.example.invalid'
            DataverseRuntimeValues = @{
                DataverseEnvVar_contoso_APIEndpoint = [pscustomobject]@{
                    Value = 'https://api.example.invalid'
                    IsConfigured = $true
                    IsSensitive = $false
                }
                DataverseEnvVar_contoso_APIKey = [pscustomobject]@{
                    Value = $null
                    IsConfigured = $true
                    IsSensitive = $true
                }
            }
        }
        $destination = [pscustomobject]@{ Url = 'https://test.example.invalid' }

        Copy-SetupDataverseRuntimeValueState -Source $source -Destination $destination | Out-Null
        Update-SetupDataverseRuntimeValueState `
            -EnvironmentConfiguration $destination `
            -RuntimeName 'DataverseEnvVar_contoso_APIEndpoint' `
            -Value 'https://other.example.invalid' `
            -IsConfigured:$true `
            -IsSensitive:$false

        $source.DataverseRuntimeValues.DataverseEnvVar_contoso_APIEndpoint.Value | Should -Be 'https://api.example.invalid'
        $destination.DataverseRuntimeValues.DataverseEnvVar_contoso_APIEndpoint.Value | Should -Be 'https://other.example.invalid'
        [object]::ReferenceEquals($source.DataverseRuntimeValues, $destination.DataverseRuntimeValues) | Should -BeFalse
        [object]::ReferenceEquals(
            $source.DataverseRuntimeValues.DataverseEnvVar_contoso_APIEndpoint,
            $destination.DataverseRuntimeValues.DataverseEnvVar_contoso_APIEndpoint
        ) | Should -BeFalse
        $destination.DataverseRuntimeValues.Contains('DataverseEnvVar_contoso_APIKey') | Should -BeFalse
    }

    It 'lists cleared non-sensitive overrides for provider deletion' {
        $environment = [pscustomobject]@{
            DataverseRuntimeValues = @{
                DataverseEnvVar_contoso_APIEndpoint = [pscustomobject]@{
                    Value = ''
                    IsConfigured = $false
                    IsSensitive = $false
                }
            }
        }

        $writeSet = Get-SetupDataverseRuntimeValueWriteSet -EnvironmentConfiguration $environment

        $writeSet.VariablesToDelete | Should -Contain 'DataverseEnvVar_contoso_APIEndpoint'
        $writeSet.Variables.Count | Should -Be 0
    }

    It 'schedules unconfigured sensitive runtime values for provider deletion' {
        $environment = [pscustomobject]@{
            DataverseRuntimeValues = @{
                DataverseEnvVar_contoso_APIKey = [pscustomobject]@{
                    Value = 'plaintext-value'
                    IsConfigured = $false
                    IsSensitive = $true
                }
            }
        }
        $requirements = @([pscustomobject]@{
                RuntimeName = 'DataverseEnvVar_contoso_APIKey'
                IsSensitive = $true
            })

        $writeSet = Get-SetupDataverseRuntimeValueWriteSet `
            -EnvironmentConfiguration $environment `
            -RuntimeValueRequirements $requirements

        $writeSet.VariablesToDelete | Should -Contain 'DataverseEnvVar_contoso_APIKey'
        $writeSet.SecretVariables.Count | Should -Be 0
        $writeSet.SensitiveVariableNames | Should -Contain 'DataverseEnvVar_contoso_APIKey'
    }

    It 'excludes values for deselected solutions and schedules provider cleanup' {
        $environment = [pscustomobject]@{
            DataverseRuntimeValues = @{
                DataverseConnRef_contoso_sharedsharepointonline = [pscustomobject]@{
                    Value = '00000000-0000-0000-0000-000000000001'
                    IsConfigured = $true
                    IsSensitive = $false
                }
                DataverseEnvVar_contoso_APIEndpoint = [pscustomobject]@{
                    Value = 'https://api.example.invalid'
                    IsConfigured = $true
                    IsSensitive = $false
                }
                DataverseEnvVar_contoso_APIKey = [pscustomobject]@{
                    Value = 'example-secret-value'
                    IsConfigured = $true
                    IsSensitive = $true
                }
            }
        }
        $requirements = @([pscustomobject]@{
                RuntimeName = 'DataverseConnRef_contoso_sharedsharepointonline'
            })

        $writeSet = Get-SetupDataverseRuntimeValueWriteSet `
            -EnvironmentConfiguration $environment `
            -RuntimeValueRequirements $requirements

        $writeSet.Variables.Count | Should -Be 1
        $writeSet.Variables.ContainsKey('DataverseConnRef_contoso_sharedsharepointonline') | Should -BeTrue
        $writeSet.SecretVariables.Count | Should -Be 0
        $writeSet.VariablesToDelete | Should -Contain 'DataverseEnvVar_contoso_APIEndpoint'
        $writeSet.VariablesToDelete | Should -Contain 'DataverseEnvVar_contoso_APIKey'
        $writeSet.SecretsToDelete | Should -Contain 'DataverseEnvVar_contoso_APIKey'
    }

    It 'edits a sensitive Dataverse value through masked input and marks it configured' {
        $script:runtimeValueEditorSelections = [System.Collections.Generic.Queue[int]]::new()
        $script:runtimeValueEditorSelections.Enqueue(0)
        $script:runtimeValueEditorSelections.Enqueue(1)
        Mock Select-FromMenu { return $script:runtimeValueEditorSelections.Dequeue() }
        Mock Read-SecretText { return 'example-secret-value' }
        $environment = [pscustomobject]@{ ShortName = 'PROD' }
        $requirement = [pscustomobject]@{
            Kind = 'Environment variable'
            RuntimeName = 'DataverseEnvVar_contoso_APIKey'
            DisplayName = 'API key'
            IsSensitive = $true
            HasDefaultValue = $false
        }

        Invoke-SetupDataverseRuntimeValueEditor -EnvironmentConfiguration $environment -Requirements @($requirement)

        $state = Get-SetupDataverseRuntimeValueState -EnvironmentConfiguration $environment -RuntimeName 'DataverseEnvVar_contoso_APIKey'
        $state.IsConfigured | Should -BeTrue
        $state.IsSensitive | Should -BeTrue
        $state.Value | Should -Be 'example-secret-value'
        Should -Invoke Read-SecretText -Times 1 -Exactly
    }

    It 'shows environment-variable metadata in the editor and rejects a value that breaks the rules' {
        $script:runtimeValueEditorSelections = [System.Collections.Generic.Queue[int]]::new()
        $script:runtimeValueEditorSelections.Enqueue(0)
        $script:runtimeValueEditorSelections.Enqueue(1)
        $script:runtimeValueEditorAnswers = [System.Collections.Generic.Queue[object]]::new()
        $script:runtimeValueEditorAnswers.Enqueue('short')
        $script:runtimeValueEditorAnswers.Enqueue('https://contoso.sharepoint.com/sites/hr')
        $script:runtimeValueGuidance = [System.Collections.Generic.List[object]]::new()
        Mock Select-FromMenu { return $script:runtimeValueEditorSelections.Dequeue() }
        Mock Read-TextWithDefault {
            $script:runtimeValueGuidance.Add(@($PromptGuidanceLines))
            return $script:runtimeValueEditorAnswers.Dequeue()
        }
        $environment = [pscustomobject]@{ ShortName = 'TEST' }
        $definition = Get-AlmEnvironmentVariableDefinitionMetadata -Definition @{
            schemaname         = 'contoso_url'
            isrequired         = 1
            hint               = 'https://contoso.sharepoint.com/sites/hr'
            learnmoreurl       = 'https://example.invalid/runbook'
            inputcontrolconfig = '{"control":{"customerrormessage":"Enter the full site URL"},"validation":{"minlength":30}}'
        }
        $requirement = [pscustomobject]@{
            Kind               = 'Environment variable'
            Name               = 'contoso_url'
            RuntimeName        = 'DataverseEnvVar_contoso_url'
            DisplayName        = 'Site URL'
            IsSensitive        = $false
            HasDefaultValue    = $false
            IsRequired         = $true
            Hint               = 'https://contoso.sharepoint.com/sites/hr'
            LearnMoreUrl       = 'https://example.invalid/runbook'
            DefinitionMetadata = $definition
        }

        Invoke-SetupDataverseRuntimeValueEditor -EnvironmentConfiguration $environment -Requirements @($requirement)

        $state = Get-SetupDataverseRuntimeValueState -EnvironmentConfiguration $environment -RuntimeName 'DataverseEnvVar_contoso_url'
        $state.Value | Should -Be 'https://contoso.sharepoint.com/sites/hr'
        Should -Invoke Read-TextWithDefault -Times 2 -Exactly
        ($script:runtimeValueGuidance[0] -join "`n") | Should -Match 'Hint or example: https://contoso\.sharepoint\.com/sites/hr'
        ($script:runtimeValueGuidance[0] -join "`n") | Should -Match 'Learn more: https://example\.invalid/runbook'
        ($script:runtimeValueGuidance[0] -join "`n") | Should -Match 'Minimum length: 30'
    }

    It 'opens the selected DEV environment editor directly from the setup menu' {
        $initial = [pscustomobject]@{
            BranchName = 'main'
            DevEnvironmentConfiguration = [pscustomobject]@{ ShortName = 'Dev-main' }
            Environments = @()
            BuildValidationEnabled = $false
        }
        $target = [pscustomobject]@{
            Kind = 'DevEnvironment'
            BranchName = 'main'
            EnvironmentName = 'Dev-main'
        }

        $result = @(Select-BranchEnvironmentMapping `
            -InitialBranchMappings @($initial) `
            -BranchOnly `
            -InitialEditTarget $target `
            -EditDevEnvironmentScriptBlock {
                param($allMappings, $mappingToEdit, $environmentNameToEdit)
                @($allMappings).Count | Should -Be 1
                $mappingToEdit.BranchName | Should -Be main
                $environmentNameToEdit | Should -Be 'Dev-main'
                [pscustomobject]@{ ShortName = 'Dev-updated' }
            })

        $result[0].DevEnvironmentConfiguration.ShortName | Should -Be 'Dev-updated'
        $script:menuAnswers.Count | Should -Be 0
    }

    It 'opens the selected Dataverse runtime values editor for the requested environment' {
        $initial = [pscustomobject]@{
            BranchName = 'main'
            DevEnvironmentConfiguration = [pscustomobject]@{ ShortName = 'Dev-main' }
            Environments = @([pscustomobject]@{ ShortName = 'TEST' })
            BuildValidationEnabled = $false
        }
        $target = [pscustomobject]@{
            Kind = 'DataverseRuntimeValues'
            BranchName = 'main'
            EnvironmentName = 'TEST'
            EnvironmentKind = 'Deployment'
        }

        $result = @(Select-BranchEnvironmentMapping `
            -InitialBranchMappings @($initial) `
            -BranchOnly `
            -InitialEditTarget $target `
            -EditDataverseRuntimeValuesScriptBlock {
                param($allMappings, $mappingToEdit, $environmentKind, $environmentName)
                @($allMappings).Count | Should -Be 1
                $mappingToEdit.BranchName | Should -Be main
                $environmentKind | Should -Be Deployment
                $environmentName | Should -Be TEST
            })

        $result[0].Environments[0].ShortName | Should -Be TEST
        $script:menuAnswers.Count | Should -Be 0
    }

    It 'opens the selected deployment environment editor for that branch and environment' {
        $initial = [pscustomobject]@{
            BranchName = 'main'
            Environments = @([pscustomobject]@{ ShortName = 'PROD' }, [pscustomobject]@{ ShortName = 'TEST' })
            BuildValidationEnabled = $false
        }
        $target = [pscustomobject]@{
            Kind = 'DeploymentEnvironment'
            BranchName = 'main'
            EnvironmentName = 'TEST'
        }

        $result = @(Select-BranchEnvironmentMapping `
            -InitialBranchMappings @($initial) `
            -BranchOnly `
            -InitialEditTarget $target `
            -EditDeploymentEnvironmentsScriptBlock {
                param($allMappings, $mappingToEdit, $environmentNameToEdit)
                @($allMappings).Count | Should -Be 1
                $mappingToEdit.BranchName | Should -Be main
                $environmentNameToEdit | Should -Be TEST
                @([pscustomobject]@{ ShortName = 'PROD' }, [pscustomobject]@{ ShortName = 'UAT' })
            })

        $result[0].Environments.ShortName | Should -Be @('PROD', 'UAT')
        $script:menuAnswers.Count | Should -Be 0
    }

    It 'opens the selected BUILD-validation editor directly from the setup menu' {
        $initial = [pscustomobject]@{
            BranchName = 'main'
            Environments = @()
            BuildValidationEnabled = $true
            BuildValidationEnvironmentName = 'Build-main'
        }
        $target = [pscustomobject]@{
            Kind = 'BuildValidation'
            BranchName = 'main'
            EnvironmentName = 'Build-main'
        }

        $result = @(Select-BranchEnvironmentMapping `
            -InitialBranchMappings @($initial) `
            -BranchOnly `
            -InitialEditTarget $target `
            -EditBuildValidationScriptBlock {
                param($allMappings, $mappingToEdit, $environmentNameToEdit)
                @($allMappings).Count | Should -Be 1
                $mappingToEdit.BranchName | Should -Be main
                $environmentNameToEdit | Should -Be 'Build-main'
                [pscustomobject]@{
                    BuildValidationEnabled = $true
                    BuildValidationEnvironmentName = 'Build-updated'
                    BuildValidationBaselineRelease = ''
                    BuildValidationEnvironmentConfiguration = $null
                    ExistingBuildValidationEnvironment = $null
                }
            })

        $result[0].BuildValidationEnabled | Should -BeTrue
        $result[0].BuildValidationEnvironmentName | Should -Be 'Build-updated'
        $script:menuAnswers.Count | Should -Be 0
    }

    It 'disables a configured DEV environment from the branch editor' {
        foreach ($answer in @('main', 'Disable DEV environment', 'Done', 'Done')) { $script:menuAnswers.Enqueue($answer) }
        $dev = [pscustomobject]@{ ShortName = 'Dev-main'; Url = 'https://dev.example.com' }
        $initial = @([pscustomobject]@{
            BranchName = 'main'
            DevEnvironmentConfiguration = $dev
            ExistingDevEnvironment = $dev
            Environments = @()
        })

        $result = @(Select-BranchEnvironmentMapping `
            -InitialBranchMappings $initial `
            -EditDevEnvironmentScriptBlock { throw 'The DEV editor must not open when disabling.' })

        $result.Count | Should -Be 1
        $result[0].DevEnvironmentConfiguration | Should -BeNullOrEmpty
        $script:menuAnswers.Count | Should -Be 0
    }

    It 'renames a branch, assigns a target exclusively, then removes another branch' {
        Mock Select-MultipleFromMenu {
            $script:assignmentItems = @($Items)
            [pscustomobject]@{ Items = @('QA - QA'); Cancelled = $false }
        }
        Mock Read-YesNo { $true }
        foreach ($answer in @(
                'main'
                'Rename branch'
                'Assign environments'
                'Done'
                'develop'
                'Remove branch mapping'
                'Done'
            )) { $script:menuAnswers.Enqueue($answer) }
        $script:textAnswers.Enqueue('release')
        $qa = [pscustomobject]@{ ShortName = 'QA'; FriendlyName = 'QA'; Url = 'https://qa.example.com' }
        $prod = [pscustomobject]@{ ShortName = 'PROD'; FriendlyName = 'Production'; Url = 'https://prod.example.com' }
        $initial = @([pscustomobject]@{ BranchName = 'main'; Environments = @() }, [pscustomobject]@{ BranchName = 'develop'; Environments = @($prod) })
        $result = @(Select-BranchEnvironmentMapping -EnvironmentConfigurations @($qa, $prod) -InitialBranchMappings $initial)
        $result.Count | Should -Be 1
        $result[0].BranchName | Should -Be release
        $result[0].Environments[0].ShortName | Should -Be QA
        $script:assignmentItems | Should -Be @('QA - QA')
        $script:menuAnswers.Count | Should -Be 0
    }

    It 'adds and edits a deployment target and invokes both callback contracts' {
        Mock Read-YesNo { $false }
        foreach ($answer in @('Add an environment', 'TEST - Test (https://test.example.com)', 'Edit environment', 'Done')) { $script:menuAnswers.Enqueue($answer) }
        $result = @(Select-ConfiguredDeploymentEnvironment -AddEnvironmentScriptBlock {
            param($currentSelections)
            @($currentSelections).Count | Should -Be 0
            [pscustomobject]@{ ShortName = 'TEST'; FriendlyName = 'Test'; Url = 'https://test.example.com'; Credentials = $null; ServiceAccountUPN = '' }
        } -EditEnvironmentScriptBlock {
            param($currentSelections, $environment, $index)
            @($currentSelections).Count | Should -Be 1
            $index | Should -Be 0
            $environment.FriendlyName = 'Edited'
            $environment
        })
        $result.Count | Should -Be 1
        $result[0].FriendlyName | Should -Be Edited
    }

    It 'does not offer environment editing when no edit callback is available' {
        $environment = [pscustomobject]@{
            ShortName = 'TEST'
            FriendlyName = 'Test'
            Url = 'https://test.example.com'
        }
        $script:recordMenuItems = @()
        $script:menuAnswers.Enqueue('TEST - Test (https://test.example.com)')
        $script:menuAnswers.Enqueue({
                param($items)
                $script:recordMenuItems = @($items)
                'Done'
            })
        $script:menuAnswers.Enqueue('Done')

        $result = @(Select-ConfiguredDeploymentEnvironment `
            -InitialEnvironments @($environment) `
            -AddEnvironmentScriptBlock { throw 'The existing environment must not be added.' })

        $script:recordMenuItems | Should -Not -Contain 'Edit environment'
        $script:recordMenuItems | Should -Contain 'Remove environment'
        $result[0].ShortName | Should -Be 'TEST'
        $script:menuAnswers.Count | Should -Be 0
    }

    It 'marks deployment table rows non-editable when no edit callback is available' {
        $environment = [pscustomobject]@{
            ShortName = 'TEST'
            FriendlyName = 'Test'
            Url = 'https://test.example.com'
        }
        $script:deploymentMenuSections = @()
        $script:deploymentMenuCount = 0
        Mock Select-FromMenu {
            param($Items, $MenuSections)
            if (@($MenuSections).Count -gt 0) {
                $script:deploymentMenuSections = @($MenuSections)
                $script:deploymentMenuCount++
                if ($script:deploymentMenuCount -eq 1) {
                    return 1
                }
            }
            [array]::IndexOf($Items, 'Done')
        }
        Mock Show-EnvironmentConfigurationTable {}

        $result = @(Select-ConfiguredDeploymentEnvironment `
            -InitialEnvironments @($environment) `
            -AddEnvironmentScriptBlock { throw 'The existing environment must not be added.' })

        $deploymentSection = @($script:deploymentMenuSections | Where-Object { $_.Title -eq 'Deployment environments' })[0]
        $deploymentSection.Rows[0].CanEdit | Should -BeFalse
        $result[0].ShortName | Should -Be 'TEST'
    }

    It 'jumps directly to editing a selected deployment environment' {
        Mock Read-YesNo { $false }
        Mock Show-EnvironmentConfigurationTable {}
        $initialEnvironment = [pscustomobject]@{
            ShortName = 'TEST'
            FriendlyName = 'Test'
            Url = 'https://test.example.com'
        }

        $result = @(Select-ConfiguredDeploymentEnvironment `
            -InitialEnvironments @($initialEnvironment) `
            -InitialEditEnvironmentName 'TEST' `
            -AddEnvironmentScriptBlock { throw 'The focused editor must not add an environment.' } `
            -EditEnvironmentScriptBlock {
                param($currentSelections, $environment, $index)
                @($currentSelections).Count | Should -Be 1
                $index | Should -Be 0
                $environment.ShortName | Should -Be TEST
                [pscustomobject]@{
                    ShortName = 'UAT'
                    FriendlyName = 'Updated'
                    Url = 'https://uat.example.com'
                }
            })

        $result.Count | Should -Be 1
        $result[0].ShortName | Should -Be UAT
        $result[0].ScheduledAnalysisEnabled | Should -BeFalse
        $script:menuAnswers.Count | Should -Be 0
    }

    It 'keeps scheduled analysis enabled when an existing deployment target is edited' {
        Mock Read-YesNo {
            if ($DefaultNo) { return $false }
            return $true
        }
        Mock Show-EnvironmentConfigurationTable {}
        foreach ($answer in @('TEST - Test (https://test.example.com)', 'Edit environment', 'Done')) {
            $script:menuAnswers.Enqueue($answer)
        }
        $initialEnvironment = [pscustomobject]@{
            ShortName = 'TEST'
            FriendlyName = 'Test'
            Url = 'https://test.example.com'
            ScheduledAnalysisEnabled = $true
        }

        $result = @(Select-ConfiguredDeploymentEnvironment `
            -InitialEnvironments @($initialEnvironment) `
            -AddEnvironmentScriptBlock { throw 'The edit flow must not add an environment.' } `
            -EditEnvironmentScriptBlock {
                param($currentSelections, $environment, $index)
                $null = @($currentSelections, $environment, $index)
                [pscustomobject]@{
                    ShortName = 'TEST'
                    FriendlyName = 'Updated'
                    Url = 'https://test.example.com'
                }
            })

        $result[0].ScheduledAnalysisEnabled | Should -BeTrue
        Should -Invoke Read-YesNo -Times 1 -Exactly -ParameterFilter { -not $DefaultNo }
    }
}

Describe 'Setup wizard navigation menu' {
    BeforeEach {
        Mock Initialize-SpectreConsole {}
        $script:wizardSelections = [System.Collections.Generic.Queue[int]]::new()
        $script:wizardMenuItems = @()
        $script:wizardDimMenuItems = @()
        $script:wizardItemStyles = @()
        $script:wizardActionMenuItems = @()
        $script:wizardActionSectionsFirst = @()
        $script:wizardPromptGuidanceLines = @()
        [Spectre.Console.AnsiConsole]::Keys.Clear()
        Mock Select-FromMenu {
            $script:wizardMenuItems += ,@($Items)
            $script:wizardDimMenuItems += ,@($DimItems)
            $script:wizardItemStyles += ,$ItemStyles
            $script:wizardActionMenuItems += ,@($ActionItems)
            $script:wizardActionSectionsFirst += [bool]$ActionSectionFirst
            $script:wizardPromptGuidanceLines += ,@($PromptGuidanceLines)
            if ($script:wizardSelections.Count -eq 0) {
                throw "Unexpected setup menu: $Title"
            }
            $script:wizardSelections.Dequeue()
        }
        # Closures resolve Select-FromMenu through Get-SetupCommandBinding. Give the
        # override the same recording behavior as the test mock so prompt menus are
        # visible in the assertions and consume the queued selections.
        Set-Variable -Name SetupCommandBindingOverrides -Scope Global -Value @{
            'Select-FromMenu' = {
                param($Title, $Items, $PromptGuidanceLines, $PromptGuidanceDocRelativePath, $PromptGuidanceRef)
                $null = @($PromptGuidanceDocRelativePath, $PromptGuidanceRef)
                $script:wizardMenuItems += ,@($Items)
                $script:wizardDimMenuItems += ,@()
                $script:wizardItemStyles += ,$null
                $script:wizardActionMenuItems += ,@()
                $script:wizardActionSectionsFirst += $false
                $script:wizardPromptGuidanceLines += ,@($PromptGuidanceLines)
                if ($script:wizardSelections.Count -eq 0) {
                    throw "Unexpected setup menu: $Title"
                }
                $script:wizardSelections.Dequeue()
            }
        }
        [Spectre.Console.AnsiConsole]::Clear()
    }

    AfterEach {
        Remove-Variable -Name SetupCommandBindingOverrides -Scope Global -ErrorAction SilentlyContinue
    }

    It 'allows existing repositories to jump between steps and invalidates later completion' {
        foreach ($selection in @(1, 0, 1, 0)) {
            $script:wizardSelections.Enqueue($selection)
        }
        $script:stepCalls = @{ First = 0; Second = 0; Apply = 0 }
        $steps = @(
            [pscustomobject]@{ Name = 'First'; Action = { $script:stepCalls.First++ } }
            [pscustomobject]@{ Name = 'Second'; Action = { $script:stepCalls.Second++ } }
        )

        $result = Invoke-SetupWizard -Title 'Setup' -Steps $steps -ApplyAction {
            $script:stepCalls.Apply++
            'applied'
        }

        $result | Should -Be applied
        $script:stepCalls.First | Should -Be 1
        $script:stepCalls.Second | Should -Be 2
        $script:stepCalls.Apply | Should -Be 1
        $script:wizardMenuItems.Count | Should -Be 4
        $script:wizardSelections.Count | Should -Be 0
    }

    It 'runs the pre-apply callback only when Apply is chosen' {
        foreach ($selection in @(0, 1, 1, 0)) {
            $script:wizardSelections.Enqueue($selection)
        }
        $script:stepCalls = @{ Preview = 0; PreApply = 0; Apply = 0 }
        $steps = @(
            [pscustomobject]@{ Name = 'First'; Action = {} }
            [pscustomobject]@{ Name = 'Second'; Action = {} }
        )

        $result = Invoke-SetupWizard `
            -Title 'Setup' `
            -Steps $steps `
            -PreviewAction { $script:stepCalls.Preview++ } `
            -PreApplyAction { $script:stepCalls.PreApply++ } `
            -ApplyAction {
                $script:stepCalls.Apply++
                'applied'
            }

        $script:stepCalls.Preview | Should -Be 1
        $script:stepCalls.PreApply | Should -Be 1
        $script:stepCalls.Apply | Should -Be 1
        $result | Should -Be applied
    }

    It 'does not run the pre-apply callback when setup exits after preview without applying' {
        $script:wizardMenuChoices = [System.Collections.Generic.Queue[string]]::new()
        @('First', 'Preview', 'Exit') | ForEach-Object { $script:wizardMenuChoices.Enqueue($_) }
        Mock Select-FromMenu {
            $choice = $script:wizardMenuChoices.Dequeue()
            $pattern = switch ($choice) {
                'First' { '*First*' }
                'Preview' { 'Preview changes' }
                'Exit' { 'Exit without applying changes' }
            }
            $item = @($Items | Where-Object { $_ -like $pattern } | Select-Object -First 1)
            return [Array]::IndexOf([string[]]$Items, [string]$item[0])
        }
        Mock Read-YesNo { $true }
        $script:stepCalls = @{ Preview = 0; PreApply = 0; Apply = 0 }
        $steps = @([pscustomobject]@{ Name = 'First'; Action = {} })

        {
            Invoke-SetupWizard `
                -Title 'Setup' `
                -Steps $steps `
                -PreviewAction { $script:stepCalls.Preview++ } `
                -PreApplyAction { $script:stepCalls.PreApply++ } `
                -ApplyAction { $script:stepCalls.Apply++ }
        } | Should -Throw 'Setup exited without applying changes.'

        $script:stepCalls.Preview | Should -Be 1
        $script:stepCalls.PreApply | Should -Be 0
        $script:stepCalls.Apply | Should -Be 0
    }

    It 'does not run the apply action when the pre-apply callback fails' {
        $script:wizardMenuChoices = [System.Collections.Generic.Queue[string]]::new()
        @('First', 'Preview', 'Apply', 'Exit') | ForEach-Object { $script:wizardMenuChoices.Enqueue($_) }
        Mock Select-FromMenu {
            $choice = $script:wizardMenuChoices.Dequeue()
            $pattern = switch ($choice) {
                'First' { '*First*' }
                'Preview' { 'Preview changes' }
                'Apply' { 'Apply changes - Ready' }
                'Exit' { 'Exit without applying changes' }
            }
            $item = @($Items | Where-Object { $_ -like $pattern } | Select-Object -First 1)
            return [Array]::IndexOf([string[]]$Items, [string]$item[0])
        }
        Mock Read-YesNo { $true }
        Mock Write-SetupWizardApplyFailure {}
        $script:stepCalls = @{ Preview = 0; PreApply = 0; Apply = 0 }
        $steps = @([pscustomobject]@{ Name = 'First'; Action = {} })

        {
            Invoke-SetupWizard `
                -Title 'Setup' `
                -Steps $steps `
                -PreviewAction { $script:stepCalls.Preview++ } `
                -RequirePreview `
                -ConfirmApplyAction { $true } `
                -PreApplyAction {
                    $script:stepCalls.PreApply++
                    throw 'Shared repository update failed.'
                } `
                -ApplyAction { $script:stepCalls.Apply++ }
        } | Should -Throw 'Setup exited without applying changes.'

        $script:stepCalls.Preview | Should -Be 1
        $script:stepCalls.PreApply | Should -Be 1
        $script:stepCalls.Apply | Should -Be 0
        Should -Invoke Write-SetupWizardApplyFailure -Times 1 -Exactly -ParameterFilter {
            $ErrorRecord.Exception.Message -eq 'Shared repository update failed.'
        }
    }

    It 'requires a successful preview before applying when configured' {
        foreach ($selection in @(0, 0, 1, 0)) {
            $script:wizardSelections.Enqueue($selection)
        }
        $script:stepCalls = @{ Preview = 0; Apply = 0 }
        $steps = @([pscustomobject]@{ Name = 'First'; Action = {} })

        Invoke-SetupWizard `
            -Title 'Setup' `
            -Steps $steps `
            -PreviewAction { $script:stepCalls.Preview++ } `
            -RequirePreview `
            -ConfirmApplyAction { $true } `
            -ApplyAction { $script:stepCalls.Apply++ }

        $script:stepCalls.Preview | Should -Be 1
        $script:stepCalls.Apply | Should -Be 1
        $script:wizardMenuItems[1] | Should -Contain 'Apply changes (preview changes first) - Not ready'
    }

    It 'invalidates the preview when a setup step changes the target' {
        foreach ($selection in @(0, 1, 3, 0, 1, 0)) {
            $script:wizardSelections.Enqueue($selection)
        }
        $script:wizardTarget = $null
        $script:previewTargets = @()
        $script:stepCalls = @{ Step = 0; Apply = 0 }
        $steps = @([pscustomobject]@{
                Name = 'Target'
                Summary = { $script:wizardTarget }
                Action = {
                    $script:stepCalls.Step++
                    $script:wizardTarget = "repository-$($script:stepCalls.Step)"
                }
            })

        Invoke-SetupWizard `
            -Title 'Setup' `
            -Steps $steps `
            -PreviewAction { $script:previewTargets += $script:wizardTarget } `
            -RequirePreview `
            -ConfirmApplyAction { $true } `
            -ApplyAction { $script:stepCalls.Apply++ }

        $script:stepCalls.Step | Should -Be 2
        $script:previewTargets | Should -Be @('repository-1', 'repository-2')
        $script:stepCalls.Apply | Should -Be 1
    }

    It 'limits new repositories to the furthest step reached' {
        foreach ($selection in @(0, 1, 0)) {
            $script:wizardSelections.Enqueue($selection)
        }
        $script:stepCalls = @{ First = 0; Second = 0; Apply = 0 }
        $steps = @(
            [pscustomobject]@{ Name = 'First'; Action = { $script:stepCalls.First++ } }
            [pscustomobject]@{ Name = 'Second'; Action = { $script:stepCalls.Second++ } }
        )

        Invoke-SetupWizard -Title 'Setup' -Steps $steps -IsNewRepository -ApplyAction {
            $script:stepCalls.Apply++
        }

        $script:stepCalls.First | Should -Be 1
        $script:stepCalls.Second | Should -Be 1
        $script:stepCalls.Apply | Should -Be 1
        $script:wizardMenuItems.Count | Should -Be 3
        $script:wizardSelections.Count | Should -Be 0
    }

    It 'returns to a nested editor caller without showing the whole-setup exit action' {
        Mock Select-FromMenu {
            $script:wizardMenuItems += ,@($Items)
            $script:wizardActionMenuItems += ,@($ActionItems)
            return $null
        }
        $steps = @([pscustomobject]@{ Name = 'Configure'; Action = {} })

        $result = Invoke-SetupWizard `
            -Title 'Environment details' `
            -Steps $steps `
            -ApplyAction { 'done' } `
            -ApplyActionName 'Done' `
            -ReturnToCaller

        $result | Should -BeNullOrEmpty
        $script:wizardMenuItems.Count | Should -Be 1
        $script:wizardMenuItems[0] | Should -Not -Contain 'Exit without applying changes'
        $script:wizardActionMenuItems[0] | Should -Not -Contain 'Exit without applying changes'
    }

    It 'shows configured summaries and reevaluates dynamic summaries after a step runs' {
        $script:wizardSummaryState = @{ Branches = 'Not configured' }
        $script:wizardSelections.Enqueue(0)
        $script:wizardSelections.Enqueue(0)
        $steps = @(
            [pscustomobject]@{
                Name = 'Configure repository settings'
                Summary = { $script:wizardSummaryState.Branches }
                Action = { $script:wizardSummaryState.Branches = 'main (PROD)' }
            }
        )

        Invoke-SetupWizard -Title 'Setup' -Steps $steps -ApplyAction {}

        $script:wizardMenuItems.Count | Should -Be 2
        $script:wizardMenuItems[0][0] | Should -Be '• Configure repository settings - Not configured'
        $script:wizardMenuItems[1][0] | Should -Be 'Apply changes - Ready'
        $script:wizardMenuItems[1][1] | Should -Be 'Exit without applying changes'
        $script:wizardMenuItems[1][2] | Should -Be '✓ Configure repository settings - main (PROD)'
    }

    It 'guides a new environment through sequential detail steps and keeps secrets out of summaries' {
        foreach ($selection in @(0, 1, 2, 3, 4, 0)) {
            $script:wizardSelections.Enqueue($selection)
        }
        $credential = [pscustomobject]@{
            Name = 'Example deployment app'
            ApplicationId = 'example-app-id'
            AuthType = 'WIF'
            ClientSecret = 'must-not-be-displayed'
        }
        $script:environmentTestCredential = $credential

        $result = Invoke-SetupEnvironmentConfigurationWizard `
            -Title 'Configure deployment environment' `
            -SelectDataverseEnvironmentAction {
                [pscustomobject]@{ FriendlyName = 'Test'; Url = 'https://test.example.com/' }
            } `
            -SelectTargetNameAction { 'TEST' } `
            -SelectCredentialsAction { $script:environmentTestCredential } `
            -SelectServiceAccountAction { 'service@example.com' } `
            -SelectBaselineAction { '@PROD' }

        $result.ShortName | Should -Be 'TEST'
        $result.FriendlyName | Should -Be 'Test'
        $result.Url | Should -Be 'https://test.example.com'
        $result.Credentials | Should -Be $credential
        $result.ServiceAccountUPN | Should -Be 'service@example.com'
        $result.ServiceAccountBusinessUnit | Should -Be ''
        $result.BaselineRelease | Should -Be '@PROD'
        $script:wizardMenuItems[0] | Should -Contain '• Target name - Not configured'
        $script:wizardMenuItems[1] | Should -Contain '✓ Dataverse environment - Test (https://test.example.com)'
        $script:wizardMenuItems[1] | Should -Contain '• Credentials - Not configured'
        $script:wizardDimMenuItems[0] | Should -Contain '• Target name - Not configured'
        $script:wizardDimMenuItems[1] | Should -Contain '• Credentials - Not configured'
        (($script:wizardMenuItems | ForEach-Object { $_ -join ' ' }) -join "`n") |
            Should -Not -Match '\(locked'
        (($script:wizardMenuItems | ForEach-Object { $_ -join ' ' }) -join "`n") |
            Should -Not -Match 'must-not-be-displayed'
        $script:wizardSelections.Count | Should -Be 0
    }

    It 'warns when a selected identity is shared with another environment and lets the user keep or replace it' {
        $peer = [pscustomobject]@{ ShortName = 'PROD'; Url = 'https://prod.example.com'; Credentials = [pscustomobject]@{ ApplicationId = 'shared-app'; TenantId = 't' }; ServiceAccountUPN = 'shared@example.com' }
        Set-SetupEnvironmentPeerProvider -Provider { @($peer) }.GetNewClosure()
        $script:identityAttempts = @(
            [pscustomobject]@{ ApplicationId = 'shared-app'; TenantId = 't'; AuthType = 'WIF' },
            [pscustomobject]@{ ApplicationId = 'own-app'; TenantId = 't'; AuthType = 'WIF' }
        )
        $script:identityAttemptIndex = 0
        try {
            # Steps 0-2, "Choose a different one" at the credential warning, step 3, "Keep it anyway" at the account warning, then Done.
            foreach ($selection in @(0, 1, 2, 0, 3, 1, 0)) {
                $script:wizardSelections.Enqueue($selection)
            }

            $result = Invoke-SetupEnvironmentConfigurationWizard `
                -Title 'Configure deployment environment' `
                -SelectDataverseEnvironmentAction { [pscustomobject]@{ FriendlyName = 'Test'; Url = 'https://test.example.com/' } } `
                -SelectTargetNameAction { 'TEST' } `
                -SelectCredentialsAction { $script:identityAttempts[$script:identityAttemptIndex++] } `
                -SelectServiceAccountAction { 'Shared@example.com' }

            $result.Credentials.ApplicationId | Should -Be 'own-app'
            $result.ServiceAccountUPN | Should -Be 'Shared@example.com'
            $script:identityAttemptIndex | Should -Be 2
            $script:wizardSelections.Count | Should -Be 0
        }
        finally {
            Set-SetupEnvironmentPeerProvider -Provider $null
        }
    }

    It 'keeps version-gated steps unavailable and explains why' {
        $script:gatedActionCalls = 0
        $steps = @(
            [pscustomobject]@{ Name = 'Required'; IsComplete = $true; Action = {} }
            [pscustomobject]@{
                Name = 'Gated feature'
                IsOptional = $true
                UnavailableReason = { 'Requires a newer shared version.' }
                Action = { $script:gatedActionCalls++ }
            }
        )
        $script:wizardSelections.Enqueue(3)
        $script:wizardSelections.Enqueue(0)

        Invoke-SetupWizard -Title 'Setup' -Steps $steps -ApplyAction {} | Out-Null

        $script:gatedActionCalls | Should -Be 0
        $script:wizardMenuItems[0] | Should -Contain 'Gated feature - Unavailable - Not configured'
        $script:wizardDimMenuItems[0] | Should -Contain 'Gated feature - Unavailable - Not configured'
        ($script:wizardPromptGuidanceLines[0] -join ' ') | Should -Not -Match 'Requires a newer shared version\.'
        ($script:wizardPromptGuidanceLines[1] -join ' ') | Should -Match 'Requires a newer shared version\.'
    }

    It 'warns about an unavailable feature only when it has custom configuration' {
        $steps = @(
            [pscustomobject]@{ Name = 'Required'; IsComplete = $true; Action = {} }
            [pscustomobject]@{
                Name = 'Configured feature'
                IsOptional = $true
                UnavailableReason = 'Requires a newer shared version.'
                UnavailableWarning = 'Configured feature has custom configuration in alm-config.psd1.'
                Action = {}
            }
        )
        $script:wizardSelections.Enqueue(3)
        $script:wizardSelections.Enqueue(0)
        $script:wizardSelections.Enqueue(1)

        Invoke-SetupWizard -Title 'Setup' -Steps $steps -ApplyAction {} | Out-Null

        ($script:wizardMenuItems[0] -join ' ') | Should -Match 'Configured feature - Configured feature has custom configuration in alm-config\.psd1\. - Unavailable - Not configured'
        $script:wizardPromptGuidanceLines[0] -join ' ' | Should -Match 'Configured feature has custom configuration in alm-config.psd1\.'
    }

    It 'shows the help of the next incomplete step in the console guidance' {
        $script:wizardSelections.Enqueue(0)
        $script:wizardSelections.Enqueue(0)
        $steps = @([pscustomobject]@{ Name = 'Configure'; Help = 'Explains the step.'; Action = {} })

        Invoke-SetupWizard -Title 'Setup' -Steps $steps -ApplyAction {} | Out-Null

        $script:wizardPromptGuidanceLines[0] | Should -Contain 'Next - Configure: Explains the step.'
    }

    It 'never marks an optional step as complete in the console menu' {
        $script:wizardSelections.Enqueue(0)
        $script:wizardSelections.Enqueue(0)
        $steps = @(
            [pscustomobject]@{ Name = 'Required'; Action = {}; IsComplete = $true }
            [pscustomobject]@{ Name = 'Extras'; Action = {}; IsComplete = $true; IsOptional = $true }
        )

        Invoke-SetupWizard -Title 'Setup' -Steps $steps -ApplyAction {} | Out-Null

        $script:wizardMenuItems[0] | Should -Contain 'Extras - Configured'
        $script:wizardMenuItems[0] | Should -Not -Contain '✓ Extras - Configured'
    }

    It 'asks before applying when steps have warnings and returns to the menu when the user goes back' {
        $script:applied = 0
        $steps = @([pscustomobject]@{ Name = 'Configure'; Action = {}; Warning = { @('Something is not ideal.', 'A second issue also needs review.') } })
        # Step, then Apply twice (the apply entry is first once every step is complete).
        foreach ($selection in @(0, 0, 0)) { $script:wizardSelections.Enqueue($selection) }
        Mock Select-FromMenu -ParameterFilter { $Title -eq 'Warnings to review before applying' } {
            $script:applyWarningGuidance = $PromptGuidanceLines
            if ($script:applyWarningCalls++ -eq 0) { 0 } else { 1 }
        }
        $script:applyWarningCalls = 0

        $result = Invoke-SetupWizard -Title 'Setup' -Steps $steps -ApplyAction { $script:applied++; 'done' }

        $script:wizardMenuItems[0] | Should -Contain '⚠ Configure - Something is not ideal. A second issue also needs review. - Not configured'
        $result | Should -Be 'done'
        $script:applied | Should -Be 1
        $script:applyWarningCalls | Should -Be 2
        $script:applyWarningGuidance | Should -Contain 'Warning: Configure: Something is not ideal.'
        $script:applyWarningGuidance | Should -Contain 'Warning: Configure: A second issue also needs review.'
    }

    It 'keeps optional environment steps unavailable until the enable step is completed' {
        foreach ($selection in @(0, 0, 1, 2, 3, 4, 0)) {
            $script:wizardSelections.Enqueue($selection)
        }
        $script:environmentTestCredential = [pscustomobject]@{
            Name = 'Example DEV app'
            ApplicationId = 'example-dev-app'
            AuthType = 'WIF'
        }

        $result = Invoke-SetupEnvironmentConfigurationWizard `
            -Title 'Configure DEV environment' `
            -OptionalConfiguration `
            -SelectDataverseEnvironmentAction {
                [pscustomobject]@{ FriendlyName = 'Development'; Url = 'https://dev.example.com/' }
            } `
            -SelectTargetNameAction { 'Dev-main' } `
            -SelectCredentialsAction { $script:environmentTestCredential } `
            -SelectServiceAccountAction { 'dev@example.com' }

        $result.ShortName | Should -Be 'Dev-main'
        $result.Url | Should -Be 'https://dev.example.com'
        $result.Credentials | Should -Be $script:environmentTestCredential
        $result.ServiceAccountUPN | Should -Be 'dev@example.com'
        $script:wizardMenuItems[0] | Should -Contain '• Enable DEV environment - Not enabled'
        $script:wizardMenuItems[1] | Should -Contain 'Enable DEV environment (recommended) - configure the branch''s Dataverse environment'
        $script:wizardMenuItems[1] | Should -Contain 'Do not enable DEV environment - this branch cannot export or provide solutions'
        $script:wizardDimMenuItems[0] | Should -Contain '• Dataverse environment - Not selected'
        $script:wizardMenuItems[2] | Should -Contain '✓ Enable DEV environment - Enabled'
        $script:wizardDimMenuItems[2] | Should -Not -Contain '• Dataverse environment - Not selected'
        $script:wizardSelections.Count | Should -Be 0
    }

    It 'adds an optional service account business unit step that accepts root and named values' {
        $script:capturedSteps = @()
        $script:seenBusinessUnit = 'not-called'
        Mock Invoke-SetupWizard {
            $script:capturedSteps = @($Steps)
            $businessUnitStep = @($Steps | Where-Object { $_.Name -eq 'Service account business unit' })[0]
            $script:businessUnitStep = $businessUnitStep
            $null = & $businessUnitStep.Action
            return & $ApplyAction
        }
        $initialConfiguration = [pscustomobject]@{
            ShortName                  = 'TEST'
            FriendlyName               = 'Test'
            Url                        = 'https://test.example.com'
            Credentials                = [pscustomobject]@{ ApplicationId = 'app'; TenantId = 't'; AuthType = 'WIF' }
            ServiceAccountUPN          = 'service@example.com'
            ServiceAccountBusinessUnit = ''
        }

        $result = Invoke-SetupEnvironmentConfigurationWizard `
            -Title 'Configure deployment environment' `
            -InitialConfiguration $initialConfiguration `
            -SelectDataverseEnvironmentAction { throw 'No Dataverse selection should be needed.' } `
            -SelectCredentialsAction { $initialConfiguration.Credentials } `
            -SelectServiceAccountAction { $initialConfiguration.ServiceAccountUPN } `
            -SelectServiceAccountBusinessUnitAction {
                param($environmentState)
                $script:seenBusinessUnit = $environmentState.ServiceAccountBusinessUnit
                ' Contoso '
            }

        $script:capturedSteps.Name | Should -Contain 'Service account business unit'
        $script:seenBusinessUnit | Should -Be ''
        $result.ServiceAccountBusinessUnit | Should -Be 'Contoso'

        & $script:businessUnitStep.Summary | Should -Be 'Contoso'
        $script:businessUnitStep.IsComplete | Should -BeTrue
        $script:businessUnitStep = $null

        Mock Invoke-SetupWizard {
            $businessUnitStep = @($Steps | Where-Object { $_.Name -eq 'Service account business unit' })[0]
            & $businessUnitStep.Summary | Should -Be 'Root business unit (default)'
            return & $ApplyAction
        }
        $rootConfiguration = [pscustomobject]@{ ShortName = 'TEST'; ServiceAccountUPN = 'service@example.com'; ServiceAccountBusinessUnit = '' }
        $rootResult = Invoke-SetupEnvironmentConfigurationWizard `
            -Title 'Configure deployment environment' `
            -InitialConfiguration $rootConfiguration `
            -SelectDataverseEnvironmentAction { throw 'No Dataverse selection should be needed.' } `
            -SelectCredentialsAction { $initialConfiguration.Credentials } `
            -SelectServiceAccountAction { $initialConfiguration.ServiceAccountUPN } `
            -SelectServiceAccountBusinessUnitAction { '' }
        $rootResult.ServiceAccountBusinessUnit | Should -Be ''
    }

    It 'returns null when the DEV enable step is declined' {
        $script:wizardSelections.Enqueue(0)
        $script:wizardSelections.Enqueue(1)

        $result = Invoke-SetupEnvironmentConfigurationWizard `
            -Title 'Configure DEV environment' `
            -OptionalConfiguration `
            -SelectDataverseEnvironmentAction { throw 'Declining must not select a Dataverse environment.' } `
            -SelectTargetNameAction { 'Dev-main' } `
            -SelectCredentialsAction { throw 'Declining must not select credentials.' } `
            -SelectServiceAccountAction { throw 'Declining must not select a service account.' }

        $result | Should -BeNullOrEmpty
        $script:wizardMenuItems[0] | Should -Contain '• Enable DEV environment - Not enabled'
        $script:wizardMenuItems[1] | Should -Contain 'Do not enable DEV environment - this branch cannot export or provide solutions'
        $script:wizardSelections.Count | Should -Be 0
    }

    It 'returns null when the optional configuration is declined from the menu' {
        $script:wizardSelections.Enqueue(6)

        $result = Invoke-SetupEnvironmentConfigurationWizard `
            -Title 'Configure DEV environment' `
            -OptionalConfiguration `
            -SelectDataverseEnvironmentAction { throw 'Declining must not select a Dataverse environment.' } `
            -SelectTargetNameAction { 'Dev-main' } `
            -SelectCredentialsAction { throw 'Declining must not select credentials.' } `
            -SelectServiceAccountAction { throw 'Declining must not select a service account.' }

        $result | Should -BeNullOrEmpty
        $script:wizardSelections.Count | Should -Be 0
    }

    It 'shows branch-generated DEV target names as complete and locked' {
        Mock Select-FromMenu {
            $script:wizardMenuItems += ,@($Items)
            $script:wizardDimMenuItems += ,@($DimItems)
            $script:wizardActionMenuItems += ,@($ActionItems)
            return $null
        }
        $configuration = [pscustomobject]@{
            ShortName = 'Dev-main'
            FriendlyName = 'Contoso Development'
            Url = 'https://contoso-development.crm.dynamics.com'
            Credentials = [pscustomobject]@{ Name = 'Example DEV app'; ApplicationId = 'example-dev'; AuthType = 'WIF' }
            ServiceAccountUPN = 'automation@example.invalid'
        }

        $result = Invoke-SetupEnvironmentConfigurationWizard `
            -Title "Configure DEV environment for branch 'main'" `
            -InitialConfiguration $configuration `
            -TargetNameIsFixed `
            -SelectDataverseEnvironmentAction { throw 'No edit action should run.' } `
            -SelectCredentialsAction { $configuration.Credentials } `
            -SelectServiceAccountAction { $configuration.ServiceAccountUPN }

        $result | Should -BeNullOrEmpty
        $script:wizardMenuItems[0] | Should -Contain '✓ Target name - Dev-main (generated from branch)'
        $script:wizardDimMenuItems[0] | Should -Contain '✓ Target name - Dev-main (generated from branch)'
    }

    It 'clears credentials and service-account ownership when the Dataverse environment changes' {
        foreach ($selection in @(1, 1, 2, 0)) {
            $script:wizardSelections.Enqueue($selection)
        }
        $oldCredential = [pscustomobject]@{ Name = 'Old app'; ApplicationId = 'old-app'; AuthType = 'WIF' }
        $newCredential = [pscustomobject]@{ Name = 'New app'; ApplicationId = 'new-app'; AuthType = 'WIF' }
        $script:environmentTestCredential = $newCredential
        $initialConfiguration = [pscustomobject]@{
            ShortName = 'TEST'
            FriendlyName = 'Old'
            Url = 'https://old.example.com'
            Credentials = $oldCredential
            ServiceAccountUPN = 'old-service@example.com'
            ServiceAccountBusinessUnit = 'OldBU'
        }

        $result = Invoke-SetupEnvironmentConfigurationWizard `
            -Title 'Configure deployment environment' `
            -InitialConfiguration $initialConfiguration `
            -SelectDataverseEnvironmentAction {
                [pscustomobject]@{ FriendlyName = 'New'; Url = 'https://new.example.com' }
            } `
            -SelectCredentialsAction {
                param($environmentState)
                $environmentState.Credentials | Should -BeNullOrEmpty
                $script:environmentTestCredential
            } `
            -SelectServiceAccountAction {
                param($environmentState)
                $environmentState.ServiceAccountUPN | Should -BeNullOrEmpty
                'new-service@example.com'
            }

        $result.Url | Should -Be 'https://new.example.com'
        $result.Credentials | Should -Be $newCredential
        $result.ServiceAccountUPN | Should -Be 'new-service@example.com'
        $result.ServiceAccountBusinessUnit | Should -Be ''
        $script:wizardSelections.Count | Should -Be 0
    }

    It 'retains credentials when selecting the first Dataverse environment' {
        foreach ($selection in @(0, 1, 2, 0)) {
            $script:wizardSelections.Enqueue($selection)
        }
        $credential = [pscustomobject]@{ Name = 'DEV app'; ApplicationId = 'dev-app'; AuthType = 'WIF' }

        $result = Invoke-SetupEnvironmentConfigurationWizard `
            -Title 'Configure DEV environment' `
            -InitialConfiguration ([pscustomobject]@{
                Credentials = $credential
                ServiceAccountUPN = 'dev@example.com'
            }) `
            -SelectDataverseEnvironmentAction {
                [pscustomobject]@{ FriendlyName = 'Development'; Url = 'https://dev.example.com' }
            } `
            -SelectCredentialsAction {
                param($environmentState)
                $environmentState.Credentials | Should -Be $credential
                $credential
            } `
            -SelectServiceAccountAction {
                param($environmentState)
                $environmentState.ServiceAccountUPN | Should -Be 'dev@example.com'
                'dev@example.com'
            }

        $result.Url | Should -Be 'https://dev.example.com'
        $result.Credentials | Should -Be $credential
        $result.ServiceAccountUPN | Should -Be 'dev@example.com'
        $script:wizardSelections.Count | Should -Be 0
    }

    It 'shows nested step rows and passes the selected subitem target to its action' {
        $script:wizardSelections.Enqueue(2)
        $script:wizardSelections.Enqueue(0)
        $script:selectedMenuTargets = @()
        $steps = @(
            [pscustomobject]@{
                Name = 'Configure branches, dev and deployment envs'
                Summary = { throw 'Subitem rows replace the compact summary.' }
                SubItems = {
                    @(
                        [pscustomobject]@{
                            Label = 'main'
                            Depth = 1
                            Target = [pscustomobject]@{ Kind = 'Branch'; BranchName = 'main' }
                        }
                        [pscustomobject]@{
                            Label = 'DEV: Dev-main (main)'
                            Depth = 2
                            Target = [pscustomobject]@{ Kind = 'DevEnvironment'; BranchName = 'main'; EnvironmentName = 'Dev-main' }
                        }
                    )
                }
                Action = {
                    param($selectedTarget)
                    $script:selectedMenuTargets += $selectedTarget
                }
            }
        )

        $result = Invoke-SetupWizard -Title 'Setup' -Steps $steps -ApplyAction { 'applied' }

        $result | Should -Be applied
        $script:wizardMenuItems[0] | Should -Be @(
            '• Configure branches, dev and deployment envs'
            '  ├ main'
            '    > DEV: Dev-main (main)'
            'Apply changes (finish all setup steps first) - Not ready'
            'Exit without applying changes'
        )
        $script:wizardMenuItems[1][2] | Should -Be '✓ Configure branches, dev and deployment envs'
        $script:wizardItemStyles[0]['  ├ main'] | Should -Be 'magenta'
        $script:wizardItemStyles[0]['• Configure branches, dev and deployment envs'] | Should -Be 'white'
        $script:wizardItemStyles[0].ContainsKey('    > DEV: Dev-main (main)') | Should -BeFalse
        $script:selectedMenuTargets.Count | Should -Be 1
        $script:selectedMenuTargets[0].Kind | Should -Be DevEnvironment
        $script:selectedMenuTargets[0].BranchName | Should -Be main
    }

    It 'uses a type-specific marker for every nested console row' {
        Get-SetupWizardSubItemMarker -SubItem ([pscustomobject]@{ Target = [pscustomobject]@{ Kind = 'Branch' } }) | Should -Be '├'
        Get-SetupWizardSubItemMarker -SubItem ([pscustomobject]@{ Target = [pscustomobject]@{ Kind = 'DevEnvironment' } }) | Should -Be '>'
        Get-SetupWizardSubItemMarker -SubItem ([pscustomobject]@{ Target = [pscustomobject]@{ Kind = 'BuildValidation' } }) | Should -Be '>'
        Get-SetupWizardSubItemMarker -SubItem ([pscustomobject]@{ Target = [pscustomobject]@{ Kind = 'DeploymentEnvironment' } }) | Should -Be '>'
        Get-SetupWizardSubItemMarker -SubItem ([pscustomobject]@{ Target = [pscustomobject]@{ Kind = 'Solution' } }) | Should -Be '-'
        Get-SetupWizardSubItemMarker -SubItem ([pscustomobject]@{ Icon = 'plus'; Target = [pscustomobject]@{ Kind = 'AddBranch' } }) | Should -Be '+'
    }

    It 'shows an unavailable shared repository as incomplete with its reason until selected' {
        $script:wizardSharedRepositoryState = @{
            ValidationError = "Configured repository 'old-templates' was not found."
        }
        $script:wizardSelections.Enqueue(0)
        $script:wizardSelections.Enqueue(0)
        $steps = @(
            [pscustomobject]@{
                Name = 'Select shared repository'
                Summary = {
                    if ($script:wizardSharedRepositoryState.ValidationError) {
                        "Unavailable: $($script:wizardSharedRepositoryState.ValidationError)"
                    }
                    else {
                        'shared-templates (main)'
                    }
                }
                Action = { $script:wizardSharedRepositoryState.ValidationError = '' }
                IsComplete = $false
            }
        )

        Invoke-SetupWizard -Title 'Setup' -Steps $steps -ApplyAction {}

        $script:wizardMenuItems.Count | Should -Be 2
        $script:wizardMenuItems[0][0] | Should -Be '• Select shared repository - Unavailable: Configured repository ''old-templates'' was not found.'
        $script:wizardMenuItems[1][1] | Should -Be 'Exit without applying changes'
        $script:wizardMenuItems[1][2] | Should -Be '✓ Select shared repository - shared-templates (main)'
    }

    It 'keeps incomplete steps in supplied order and puts Apply first only when ready' {
        foreach ($selection in @(0, 1, 0)) {
            $script:wizardSelections.Enqueue($selection)
        }
        $script:stepCalls = @{ First = 0; Second = 0; Apply = 0 }
        $steps = @(
            [pscustomobject]@{ Name = 'First'; Action = { $script:stepCalls.First++ } }
            [pscustomobject]@{ Name = 'Second'; Action = { $script:stepCalls.Second++ } }
        )

        $result = Invoke-SetupWizard -Title 'Setup' -Steps $steps -ApplyAction {
            $script:stepCalls.Apply++
            'applied'
        }

        $result | Should -Be applied
        $script:wizardMenuItems.Count | Should -Be 3
        $script:wizardMenuItems[0][0] | Should -Be '• First - Not configured'
        $script:wizardMenuItems[0][1] | Should -Be '• Second - Not configured'
        $script:wizardMenuItems[0][2] | Should -Be 'Apply changes (finish all setup steps first) - Not ready'
        $script:wizardMenuItems[0][3] | Should -Be 'Exit without applying changes'
        $script:wizardMenuItems[1][0] | Should -Be '✓ First - Complete'
        $script:wizardMenuItems[1][1] | Should -Be '• Second - Not configured'
        $script:wizardMenuItems[1][2] | Should -Be 'Apply changes (finish all setup steps first) - Not ready'
        $script:wizardMenuItems[1][3] | Should -Be 'Exit without applying changes'
        $script:wizardMenuItems[2][0] | Should -Be 'Apply changes - Ready'
        $script:wizardMenuItems[2][1] | Should -Be 'Exit without applying changes'
        $script:stepCalls.First | Should -Be 1
        $script:stepCalls.Second | Should -Be 1
        $script:stepCalls.Apply | Should -Be 1
    }

    It 'omits the status marker for an optional step that is not started' {
        foreach ($selection in @(0, 0)) {
            $script:wizardSelections.Enqueue($selection)
        }
        $script:stepCalls = @{ Required = 0; Optional = 0 }
        $steps = @(
            [pscustomobject]@{ Name = 'Required'; Action = { $script:stepCalls.Required++ } }
            [pscustomobject]@{ Name = 'Optional'; IsOptional = $true; Action = { $script:stepCalls.Optional++ } }
        )

        Invoke-SetupWizard -Title 'Setup' -Steps $steps -ApplyAction {} | Out-Null

        $script:wizardMenuItems[0][0] | Should -Be '• Required - Not configured'
        $script:wizardMenuItems[0][1] | Should -Be 'Optional - Not configured'
    }

    It 'keeps the reason for an unavailable sequential step visible after the menu redraws' {
        foreach ($selection in @(1, 0, 1, 0)) {
            $script:wizardSelections.Enqueue($selection)
        }
        $script:stepCalls = @{ First = 0; Second = 0; Apply = 0 }
        $steps = @(
            [pscustomobject]@{ Name = 'First'; Action = { $script:stepCalls.First++ } }
            [pscustomobject]@{ Name = 'Second'; Action = { $script:stepCalls.Second++ } }
        )

        Invoke-SetupWizard -Title 'Setup' -Steps $steps -RequireSequentialSteps -ApplyAction {
            $script:stepCalls.Apply++
        }

        $script:wizardPromptGuidanceLines[1] |
            Should -Contain 'Complete the earlier setup steps before moving forward.'
        $script:wizardPromptGuidanceLines[2] |
            Should -Not -Contain 'Complete the earlier setup steps before moving forward.'
        $script:stepCalls.First | Should -Be 1
        $script:stepCalls.Second | Should -Be 1
        $script:stepCalls.Apply | Should -Be 1
    }

    It 'advances sequential progress past an auto-completed locked step' {
        foreach ($selection in @(0, 2, 0)) {
            $script:wizardSelections.Enqueue($selection)
        }
        $script:stepCalls = @{ First = 0; Locked = 0; Second = 0; Apply = 0 }
        $steps = @(
            [pscustomobject]@{ Name = 'First'; Action = { $script:stepCalls.First++ }; IsComplete = $false }
            [pscustomobject]@{ Name = 'Locked'; Action = { $script:stepCalls.Locked++ }; IsComplete = $true; IsLocked = $true }
            [pscustomobject]@{ Name = 'Second'; Action = { $script:stepCalls.Second++ }; IsComplete = $false }
        )

        Invoke-SetupWizard -Title 'Setup' -Steps $steps -RequireSequentialSteps -ApplyAction {
            $script:stepCalls.Apply++
        }

        $script:wizardDimMenuItems[0] | Should -Contain '• Second - Not configured'
        $script:wizardPromptGuidanceLines[1] |
            Should -Not -Contain 'Complete the earlier setup steps before moving forward.'
        $script:stepCalls.First | Should -Be 1
        $script:stepCalls.Second | Should -Be 1
        $script:stepCalls.Apply | Should -Be 1
    }

    It 'refreshes dynamic locks and completion when repository selection changes' {
        foreach ($selection in @(2, 2, 1, 0)) {
            $script:wizardSelections.Enqueue($selection)
        }
        $script:repositoryIsNew = $true
        $script:strategyChosen = $false
        $script:stepCalls = @{ Strategy = 0; Apply = 0 }
        $steps = @(
            [pscustomobject]@{
                Name = 'Select repository'
                IsComplete = $true
                Action = { $script:repositoryIsNew = $false }
            }
            [pscustomobject]@{
                Name = 'Define update strategy'
                IsLocked = { $script:repositoryIsNew }
                IsComplete = { $script:repositoryIsNew -or $script:strategyChosen }
                Action = {
                    $script:stepCalls.Strategy++
                    $script:strategyChosen = $true
                }
            }
        )

        Invoke-SetupWizard -Title 'Setup' -Steps $steps -ApplyAction {
            $script:stepCalls.Apply++
        }

        $script:stepCalls.Strategy | Should -Be 1
        $script:stepCalls.Apply | Should -Be 1
        $script:wizardMenuItems[1] | Should -Contain 'Apply changes (finish all setup steps first) - Not ready'
        $script:wizardDimMenuItems[1] | Should -Not -Contain '• Define update strategy - Not configured'
    }

    It 'prints headless preview summaries without opening the interactive review' {
        $script:previewSummaryCalls = 0
        $script:reviewedFileChanges = $null
        Mock Show-SetupReviewActionDetails { $script:reviewedFileChanges = $ActionItem.FileChange }

        Show-SetupChangeReview -FileChanges @([pscustomobject]@{ Path = 'alm-config.psd1'; Status = 'Modified' }) -SummaryAction { $script:previewSummaryCalls++ } -PreviewOnly -SkipReview

        $script:previewSummaryCalls | Should -Be 1
        $script:reviewedFileChanges.Path | Should -Be 'alm-config.psd1'
        Should -Invoke Select-FromMenu -Times 0 -Exactly
    }

    It 'keeps Preview optional and unavailable until required setup steps are complete' {
        foreach ($selection in @(1, 0, 1, 0)) {
            $script:wizardSelections.Enqueue($selection)
        }
        $script:previewCalls = 0
        $script:stepCalls = @{ Configure = 0; Apply = 0 }
        $steps = @(
            [pscustomobject]@{ Name = 'Configure'; Action = { $script:stepCalls.Configure++ } }
        )

        Invoke-SetupWizard -Title 'Setup' -Steps $steps -PreviewAction {
            $script:previewCalls++
        } -ApplyAction {
            $script:stepCalls.Apply++
        }

        $script:previewCalls | Should -Be 1
        $script:stepCalls.Configure | Should -Be 1
        $script:stepCalls.Apply | Should -Be 1
        $script:wizardMenuItems.Count | Should -Be 4
        $script:wizardMenuItems[0] | Should -Be $script:wizardMenuItems[1]
        $script:wizardMenuItems[0][1] | Should -Be 'Preview changes (finish all setup steps first) - Not ready'
        $script:wizardMenuItems[0][2] | Should -Be 'Apply changes (finish all setup steps first) - Not ready'
        $script:wizardMenuItems[0][3] | Should -Be 'Exit without applying changes'
        $script:wizardMenuItems[2][0] | Should -Be 'Apply changes - Ready'
        $script:wizardMenuItems[2][1] | Should -Be 'Preview changes'
        $script:wizardMenuItems[2][2] | Should -Be 'Exit without applying changes'
        $script:wizardMenuItems[2] | Should -Be $script:wizardMenuItems[3]
        $script:wizardActionMenuItems[0] | Should -Contain 'Preview changes (finish all setup steps first) - Not ready'
        $script:wizardActionMenuItems[0] | Should -Contain 'Apply changes (finish all setup steps first) - Not ready'
        $script:wizardActionMenuItems[0] | Should -Contain 'Exit without applying changes'
        $script:wizardActionMenuItems[2] | Should -Contain 'Preview changes'
        $script:wizardActionMenuItems[2] | Should -Contain 'Apply changes - Ready'
        $script:wizardActionMenuItems[2] | Should -Contain 'Exit without applying changes'
        $script:wizardActionSectionsFirst[0] | Should -BeFalse
        $script:wizardActionSectionsFirst[1] | Should -BeFalse
        $script:wizardActionSectionsFirst[2] | Should -BeTrue
        $script:wizardActionSectionsFirst[3] | Should -BeTrue
    }

    It 'allows Apply after required steps without selecting Preview' {
        foreach ($selection in @(0, 0)) {
            $script:wizardSelections.Enqueue($selection)
        }
        $script:previewCalls = 0
        $script:applyCalls = 0
        $steps = @(
            [pscustomobject]@{ Name = 'Configure'; Action = {} }
        )

        Invoke-SetupWizard -Title 'Setup' -Steps $steps -PreviewAction {
            $script:previewCalls++
        } -ApplyAction {
            $script:applyCalls++
        }

        $script:previewCalls | Should -Be 0
        $script:applyCalls | Should -Be 1
        $script:wizardMenuItems[1][0] | Should -Be 'Apply changes - Ready'
    }

    It 'requires confirmation before exiting without applying changes' {
        $script:wizardSelections.Enqueue(1)
        $script:applyCalls = 0
        $steps = @(
            [pscustomobject]@{ Name = 'Complete'; Action = {}; IsComplete = $true }
        )
        Mock Read-YesNo { $true }

        {
            Invoke-SetupWizard -Title 'Setup' -Steps $steps -ApplyAction {
                $script:applyCalls++
            }
        } | Should -Throw '*Setup exited without applying changes.*'

        $script:applyCalls | Should -Be 0
        $script:wizardActionMenuItems[0] | Should -Contain 'Exit without applying changes'
        Should -Invoke Read-YesNo -Times 1 -Exactly -ParameterFilter {
            $Prompt -eq 'Exit setup without applying changes?' -and $DefaultNo
        }
    }

    It 'returns to the menu when exit confirmation is declined' {
        foreach ($selection in @(1, 0)) {
            $script:wizardSelections.Enqueue($selection)
        }
        $script:applyCalls = 0
        $steps = @(
            [pscustomobject]@{ Name = 'Complete'; Action = {}; IsComplete = $true }
        )
        Mock Read-YesNo { $false }

        $result = Invoke-SetupWizard -Title 'Setup' -Steps $steps -ApplyAction {
            $script:applyCalls++
            'applied'
        }

        $result | Should -Be applied
        $script:applyCalls | Should -Be 1
        $script:wizardMenuItems.Count | Should -Be 2
        Should -Invoke Read-YesNo -Times 1 -Exactly -ParameterFilter { $DefaultNo }
    }

    It 'returns to the menu when exit confirmation is escaped' {
        foreach ($selection in @(1, 0)) {
            $script:wizardSelections.Enqueue($selection)
        }
        $script:applyCalls = 0
        $steps = @(
            [pscustomobject]@{ Name = 'Complete'; Action = {}; IsComplete = $true }
        )
        Mock Read-YesNo {
            throw [System.InvalidOperationException]::new('__ALM4DATAVERSE_WIZARD_BACK__')
        }

        $result = Invoke-SetupWizard -Title 'Setup' -Steps $steps -ApplyAction {
            $script:applyCalls++
            'applied'
        }

        $result | Should -Be applied
        $script:applyCalls | Should -Be 1
        $script:wizardMenuItems.Count | Should -Be 2
        Should -Invoke Read-YesNo -Times 1 -Exactly
    }

    It 'returns to the menu after apply fails and preserves selections for retry' {
        foreach ($selection in @(0, 0, 0)) {
            $script:wizardSelections.Enqueue($selection)
        }
        $script:stepCalls = @{ Configure = 0; Apply = 0 }
        $steps = @(
            [pscustomobject]@{ Name = 'Configure'; Action = { $script:stepCalls.Configure++ } }
        )

        $result = Invoke-SetupWizard -Title 'Setup' -Steps $steps -ApplyAction {
            $script:stepCalls.Apply++
            if ($script:stepCalls.Apply -eq 1) {
                throw 'Temporary publish failure'
            }
            'applied'
        }

        $result | Should -Be applied
        $script:stepCalls.Configure | Should -Be 1
        $script:stepCalls.Apply | Should -Be 2
        ([Spectre.Console.AnsiConsole]::Output -join "`n") | Should -Match 'Temporary publish failure'
        $script:wizardSelections.Count | Should -Be 0
    }
}

Describe 'Setup menu branch items' {
    It 'summarizes each selectable environment without exposing credential secrets' {
        $branchStates = @(
            [pscustomobject]@{
                BranchName = 'main'
                DevEnvironmentConfiguration = $null
                DeploymentEnvironments = @([pscustomobject]@{
                    ShortName = 'PROD'
                    FriendlyName = 'Production'
                    Url = 'https://prod.example.com'
                    Credentials = [pscustomobject]@{ Name = 'Prod deployment'; ApplicationId = 'prod-app'; AuthType = 'WIF'; ClientSecret = 'must-not-be-displayed' }
                    ServiceAccountUPN = 'deploy@example.com'
                })
                BuildValidationEnabled = $false
            },
            [pscustomobject]@{
                BranchName = 'develop'
                DevEnvironmentConfiguration = [pscustomobject]@{
                    ShortName = 'Dev-develop'
                    FriendlyName = 'Development'
                    Url = 'https://dev.example.com'
                    Credentials = [pscustomobject]@{ Name = 'Dev app'; ApplicationId = 'dev-app'; AuthType = 'WIF'; ClientSecret = 'must-not-be-displayed' }
                    ServiceAccountUPN = 'dev@example.com'
                }
                DeploymentEnvironments = @([pscustomobject]@{
                    ShortName = 'TEST'
                    FriendlyName = 'Testing'
                    Url = 'https://test.example.com'
                    Credentials = [pscustomobject]@{ Name = 'Test app'; ApplicationId = 'test-app'; AuthType = 'Secret'; ClientSecret = 'must-not-be-displayed' }
                    ServiceAccountUPN = 'test@example.com'
                })
                BuildValidationEnabled = $true
                BuildValidationEnvironmentName = 'Build-develop'
                BuildValidationEnvironmentConfiguration = [pscustomobject]@{
                    ShortName = 'Build-develop'
                    FriendlyName = 'Validation'
                    Url = 'https://build.example.com'
                    Credentials = [pscustomobject]@{ Name = 'Build app'; ApplicationId = 'build-app'; AuthType = 'WIF'; ClientSecret = 'must-not-be-displayed' }
                    ServiceAccountUPN = 'build@example.com'
                }
                BuildValidationBaselineRelease = '@PROD'
            }
        )

        $items = @(Get-SetupBranchMenuItem -BranchStates $branchStates)
        $items.Label | Should -Be @(
            'main'
            'DEV: Not configured'
            'BUILD validation: Disabled'
            'Deployment: PROD - Production (https://prod.example.com) - WIF - Prod deployment - deploy@example.com'
            'Add a deployment environment'
            'develop'
            'DEV: Dev-develop - Development (https://dev.example.com) - WIF - Dev app - dev@example.com'
            'BUILD validation: Build-develop - Validation (https://build.example.com) - WIF - Build app - build@example.com - baseline @PROD'
            'Deployment: TEST - Testing (https://test.example.com) - Secret - Test app - test@example.com'
            'Add a deployment environment'
            'Add a branch mapping'
        )
        ($items.Label -join "`n") | Should -Not -Match 'must-not-be-displayed'
        $items.Depth | Should -Be @(1, 2, 2, 2, 2, 1, 2, 2, 2, 2, 1)
        $items.Target.Kind | Should -Be @('Branch', 'DevEnvironment', 'BuildValidation', 'DeploymentEnvironment', 'AddDeploymentEnvironment', 'Branch', 'DevEnvironment', 'BuildValidation', 'DeploymentEnvironment', 'AddDeploymentEnvironment', 'AddBranch')
        $items[1].Target.EnvironmentName | Should -Be ''
        $items[2].Target.EnvironmentName | Should -Be ''
        $items[3].Target.EnvironmentName | Should -Be PROD
        $items[8].Target.EnvironmentName | Should -Be TEST
        $items[7].Target.EnvironmentName | Should -Be 'Build-develop'
        @(Get-SetupBranchMenuItem -BranchStates @()).Count | Should -Be 1
        $emptyBranchItems = @(Get-SetupBranchMenuItem -BranchStates @(
            [pscustomobject]@{
                BranchName = 'main'
                Environments = @()
                BuildValidationEnabled = $false
            }
        ))
        $emptyBranchItems.Count | Should -Be 5
        $emptyBranchItems[0].Label | Should -Be main
        $emptyBranchItems[0].Depth | Should -Be 1
        $emptyBranchItems[1].Label | Should -Be 'DEV: Not configured'
        $emptyBranchItems[1].Depth | Should -Be 2
        $emptyBranchItems[2].Label | Should -Be 'BUILD validation: Disabled'
        $emptyBranchItems[2].Depth | Should -Be 2
        $emptyBranchItems[3].Label | Should -Be 'Add a deployment environment'
        $emptyBranchItems[3].Target.Kind | Should -Be 'AddDeploymentEnvironment'
        $emptyBranchItems[4].Label | Should -Be 'Add a branch mapping'
        $emptyBranchItems[4].Target.Kind | Should -Be 'AddBranch'
    }

    It 'shows an unconfigured DEV row when DEV was declined' {
        $items = @(Get-SetupBranchMenuItem -BranchStates @(
            [pscustomobject]@{
                BranchName = 'main'
                DevEnvironmentConfiguration = $null
                ExistingDevEnvironment = [pscustomobject]@{ ShortName = 'Dev-main'; FriendlyName = 'Development'; Url = 'https://dev.example.com'; Credentials = [pscustomobject]@{ ApplicationId = 'app'; AuthType = 'WIF' }; ServiceAccountUPN = 'dev@example.com' }
                DeploymentEnvironments = @(
                    [pscustomobject]@{ ShortName = 'TEST'; FriendlyName = 'Testing'; Url = 'https://test.example.com'; Credentials = $null; ServiceAccountUPN = '' }
                )
                BuildValidationEnabled = $false
            }
        ))

        $items.Label | Should -Be @(
            'main'
            'DEV: Not configured'
            'BUILD validation: Disabled'
            'Deployment: TEST - Testing (https://test.example.com) - no credentials - no service account'
            'Add a deployment environment'
            'Add a branch mapping'
        )
        $items[1].Target.Kind | Should -Be 'DevEnvironment'
        $items[1].Target.EnvironmentName | Should -Be ''
        ($items.Label -join "`n") | Should -Not -Match 'Dev-main'

        $legacyItems = @(Get-SetupBranchMenuItem -BranchStates @(
            [pscustomobject]@{
                BranchName = 'main'
                ExistingDevEnvironment = [pscustomobject]@{ ShortName = 'Dev-main'; FriendlyName = 'Development'; Url = 'https://dev.example.com'; Credentials = [pscustomobject]@{ ApplicationId = 'app'; AuthType = 'WIF' }; ServiceAccountUPN = 'dev@example.com' }
                DeploymentEnvironments = @()
                BuildValidationEnabled = $false
            }
        ))
        $legacyItems[1].Label | Should -Be 'DEV: Dev-main - Development (https://dev.example.com) - WIF - app - dev@example.com'

        Get-SetupEnvironmentConfigurationSummary -EnvironmentConfiguration $null -IncludeBaseline |
            Should -Be 'Environment not configured - no credentials - no service account - baseline not configured'
        Get-SetupEnvironmentConfigurationSummary `
            -EnvironmentConfiguration ([pscustomobject]@{
                FriendlyName = 'Build'
                Url = 'https://build.example.com'
                Credentials = [pscustomobject]@{ ApplicationId = 'app'; AuthType = 'WIF' }
                ServiceAccountUPN = 'build@example.com'
            }) `
            -IncludeBaseline `
            -BaselineConfigured |
            Should -Be 'Build (https://build.example.com) - WIF - app - build@example.com - no baseline'
    }

    It 'uses fallback names for incomplete branch and environment records' {
        $items = @(Get-SetupBranchMenuItem -BranchStates @(
                $null
                [pscustomobject]@{ BranchName = ' ' }
                [pscustomobject]@{
                    BranchName = 'main'
                    DevEnvironmentConfiguration = [pscustomobject]@{
                        FriendlyName = 'Development'
                        Url = 'https://dev.example.com'
                        Credentials = $null
                        ServiceAccountUPN = ''
                    }
                    BuildValidationEnabled = $true
                    BuildValidationEnvironmentName = ''
                    BuildValidationEnvironmentConfiguration = $null
                    ExistingBuildValidationEnvironment = [pscustomobject]@{
                        FriendlyName = 'Build'
                        Url = 'https://build.example.com'
                        Credentials = $null
                        ServiceAccountUPN = ''
                    }
                    DeploymentEnvironments = @(
                        $null
                        [pscustomobject]@{
                            FriendlyName = 'QA'
                            Url = 'https://qa.example.com'
                            Credentials = $null
                            ServiceAccountUPN = ''
                        }
                        [pscustomobject]@{
                            Url = 'https://other.example.com'
                            Credentials = $null
                            ServiceAccountUPN = ''
                        }
                    )
                }
            ))

        $items.Count | Should -Be 7
        $items[1].Label | Should -Match '^DEV: Development'
        $items[2].Label | Should -Match '^BUILD validation: Configured - Build'
        $items[3].Label | Should -Match '^Deployment: QA'
        $items[4].Label | Should -Match '^Deployment: Environment 2'
    }

    It 'detects complete saved branch and environment configuration' {
        $credential = [pscustomobject]@{ ApplicationId = 'app'; TenantId = 'example.com'; AuthType = 'WIF' }
        $devEnvironment = [pscustomobject]@{ ShortName = 'Dev-main'; Url = 'https://dev.example.com'; Credentials = $credential; ServiceAccountUPN = 'dev@example.com' }
        $deploymentEnvironment = [pscustomobject]@{ ShortName = 'TEST'; Url = 'https://test.example.com'; Credentials = $credential; ServiceAccountUPN = 'test@example.com' }
        $buildEnvironment = [pscustomobject]@{ ShortName = 'Build-main'; Url = 'https://build.example.com'; Credentials = $credential; ServiceAccountUPN = 'build@example.com' }

        $fullyConfiguredBranch = [pscustomobject]@{
            BranchName = 'main'
            DevEnvironmentConfiguration = $devEnvironment
            DeploymentEnvironments = @($deploymentEnvironment)
            BuildValidationEnabled = $true
            BuildValidationEnvironmentConfiguration = $buildEnvironment
        }
        Test-BranchEnvironmentConfigurationComplete -BranchStates @($fullyConfiguredBranch) |
            Should -BeTrue

        $deploymentOnlyBranch = [pscustomobject]@{
            BranchName = 'main'
            DevEnvironmentConfiguration = $null
            Environments = @($deploymentEnvironment)
        }
        Test-BranchEnvironmentConfigurationComplete -BranchStates @($deploymentOnlyBranch) |
            Should -BeTrue

        $existingPropertyBranch = [pscustomobject]@{
            BranchName = 'main'
            ExistingDevEnvironment = $devEnvironment
            DeploymentEnvironments = @($deploymentEnvironment)
            BuildValidationEnabled = $true
            ExistingBuildValidationEnvironment = $buildEnvironment
        }
        Test-BranchEnvironmentConfigurationComplete -BranchStates @($existingPropertyBranch) |
            Should -BeTrue
    }

    It 'keeps saved branch configuration incomplete when the <MissingPart> is missing' -ForEach @(
        @{ MissingPart = 'short name'; MissingField = 'ShortName' }
        @{ MissingPart = 'Dataverse URL'; MissingField = 'Url' }
        @{ MissingPart = 'credentials'; MissingField = 'Credentials' }
        @{ MissingPart = 'service account'; MissingField = 'ServiceAccountUPN' }
        @{ MissingPart = 'provider configuration'; MissingField = 'ConfigurationPending' }
    ) {
        $credential = [pscustomobject]@{ ApplicationId = 'app'; TenantId = 'example.com'; AuthType = 'WIF' }
        $deploymentEnvironment = [pscustomobject]@{ ShortName = 'TEST'; Url = 'https://test.example.com'; Credentials = $credential; ServiceAccountUPN = 'test@example.com' }
        switch ($MissingField) {
            'ShortName' { $deploymentEnvironment.ShortName = '' }
            'Url' { $deploymentEnvironment.Url = '' }
            'Credentials' { $deploymentEnvironment.Credentials = $null }
            'ServiceAccountUPN' { $deploymentEnvironment.ServiceAccountUPN = '' }
            'ConfigurationPending' { $deploymentEnvironment | Add-Member -NotePropertyName ConfigurationPending -NotePropertyValue $true }
        }
        $branchStates = @(
            [pscustomobject]@{
                BranchName = 'main'
                DevEnvironmentConfiguration = [pscustomobject]@{ ShortName = 'Dev-main'; Url = 'https://dev.example.com'; Credentials = $credential; ServiceAccountUPN = 'dev@example.com' }
                DeploymentEnvironments = @($deploymentEnvironment)
            }
        )

        Test-BranchEnvironmentConfigurationComplete -BranchStates $branchStates |
            Should -BeFalse -Because "the deployment environment is missing $MissingPart"
    }

    It 'keeps saved branch configuration incomplete when it cannot supply a complete mapping' {
        $credential = [pscustomobject]@{ ApplicationId = 'app'; TenantId = 'example.com'; AuthType = 'WIF' }
        $completeEnvironment = [pscustomobject]@{ ShortName = 'TEST'; Url = 'https://test.example.com'; Credentials = $credential; ServiceAccountUPN = 'test@example.com' }

        Test-BranchEnvironmentConfigurationComplete -BranchStates @() |
            Should -BeFalse

        Test-BranchEnvironmentConfigurationComplete -BranchStates @(
            [pscustomobject]@{ BranchName = 'main'; DevEnvironmentConfiguration = $null; DeploymentEnvironments = @() }
        ) | Should -BeFalse

        Test-BranchEnvironmentConfigurationComplete -BranchStates @(
            [pscustomobject]@{ BranchName = 'main'; DevEnvironmentConfiguration = $null; ExistingDevEnvironment = $completeEnvironment; DeploymentEnvironments = @() }
        ) | Should -BeFalse

        Test-BranchEnvironmentConfigurationComplete -BranchStates @(
            [pscustomobject]@{ BranchName = 'main'; ExistingDevEnvironment = $completeEnvironment; DeploymentEnvironments = @() }
        ) | Should -BeTrue

        Test-BranchEnvironmentConfigurationComplete -BranchStates @(
            [pscustomobject]@{ BranchName = 'main'; DevEnvironmentConfiguration = $completeEnvironment; DeploymentEnvironments = @(); BuildValidationEnabled = $true; BuildValidationEnvironmentConfiguration = $null }
        ) | Should -BeFalse

        Test-BranchEnvironmentConfigurationComplete -BranchStates @(
            [pscustomobject]@{ BranchName = 'main'; DevEnvironmentConfiguration = $completeEnvironment; DeploymentEnvironments = @($completeEnvironment) }
        ) -LegacyConfigurationConversion ([pscustomobject]@{ Status = 'Failed' }) | Should -BeFalse

        Test-BranchEnvironmentConfigurationComplete -BranchStates @(
            [pscustomobject]@{ BranchName = 'main'; DevEnvironmentConfiguration = $completeEnvironment; DeploymentEnvironments = @($completeEnvironment) }
            [pscustomobject]@{ BranchName = 'develop'; DevEnvironmentConfiguration = $null; DeploymentEnvironments = @($completeEnvironment) }
        ) | Should -BeFalse
    }

    It 'apologises for a failed legacy conversion and stays silent when none is needed' {
        $failed = @(Write-AlmLegacyConfigurationConversionNotice -Conversion ([pscustomobject]@{ Status = 'Failed'; ErrorMessage = 'boom' }) 3>&1 |
            Where-Object { $_ -is [System.Management.Automation.WarningRecord] })
        $failed.Message | Should -Match 'Sorry, setup could not read the existing branch settings automatically: boom'

        $notRequired = @(Write-AlmLegacyConfigurationConversionNotice -Conversion ([pscustomobject]@{ Status = 'NotRequired' }) *>&1)
        $notRequired | Should -BeNullOrEmpty
    }

    It 'formats the single direct and pull-request publication plan' {
        $directPlan = [pscustomobject]@{
            Mode = 'Direct'
            TargetBranch = 'main'
        }
        Get-SetupSinglePublishPlanSummary -PublishPlan $directPlan |
            Should -Be "Directly commit all configured branch changes to 'main'"

        $pullRequestPlan = [pscustomobject]@{
            Mode = 'PullRequest'
            BranchName = 'setup/main'
            TargetBranch = 'main'
        }
        Get-SetupSinglePublishPlanSummary -PublishPlan $pullRequestPlan |
            Should -Be "Open or update a pull request from 'setup/main' into 'main' for all configured branches"

        Get-SetupSinglePublishPlanSummary -PublishPlan $null | Should -Be 'Not configured'
    }

    It 'lists selected solutions and distinguishes empty from unconfigured selections' {
        $solutionData = [pscustomobject]@{
            Solutions = @(
                @{ name = 'Core' }
                @{ name = 'Sales' }
            )
        }

        Get-SetupSolutionMenuSummary -SolutionData $solutionData -SourceBranch develop |
            Should -Be 'develop: Core, Sales'
        Get-SetupSolutionMenuSummary -SolutionData ([pscustomobject]@{ Solutions = @() }) |
            Should -Be 'No solutions selected'
        Get-SetupSolutionMenuSummary -SolutionData $null | Should -Be 'Not configured'
    }

    It 'omits default values and zero counts from compact solution summaries' {
        Get-SetupSolutionAdvancedSettingsSummary -Entry @{} -Compact | Should -Be ''
        Get-SetupSolutionAdvancedSettingsSummary -Entry @{ deployUnmanaged = $true } -Compact |
            Should -Be 'unmanaged'
        Get-SetupSolutionAdvancedSettingsSummary -Entry @{
            serviceAccountUpnConfigKey = 'CoreUpn'
            codeApps                   = @('code-apps/core')
            codeAppPublishMethod       = 'pac'
            solutionCheck              = @{ enabled = $false }
        } -Compact | Should -Be 'service account: CoreUpn; code apps: 1; publish: pac; check: disabled'
    }

    It 'includes managed identity counts in compact solution summaries' {
        Get-SetupSolutionAdvancedSettingsSummary -Entry @{
            managedIdentities = @(@{ name = 'contoso-keyvault' })
        } -Compact | Should -Be 'managed identities: 1'
    }

    It 'creates solution subitems with typed icons, advanced summaries and a direct add action' {
        $solutionData = [pscustomobject]@{
            Solutions = @(
                @{
                    name                       = 'Core'
                    deployUnmanaged            = $true
                    serviceAccountUpnConfigKey = 'CoreUpn'
                    codeApps                   = @('code-apps/core')
                    codeAppPublishMethod       = 'pac'
                    solutionCheck              = @{ enabled = $false }
                }
                @{ name = 'Sales' }
            )
        }

        $items = @(Get-SetupSolutionMenuItems -SolutionData $solutionData)

        $items.Label | Should -Be @(
            'Core - unmanaged; service account: CoreUpn; code apps: 1; publish: pac; check: disabled'
            'Sales'
            'Add solution'
        )
        $items.Depth | Should -Be @(1, 1, 1)
        $items.Icon | Should -Be @('solution', 'solution', 'plus')
        $items[0].Target.Kind | Should -Be 'Solution'
        $items[2].Target.Kind | Should -Be 'AddSolution'
    }
}

Describe 'Shared setup prompt and rendering contracts' {
    BeforeEach {
        Mock Initialize-SpectreConsole {}
        Mock Write-SetupConsoleBar { $false }
        # Both the wrappers and fake console hold process/session state between prompt calls.
        Clear-SetupWizardContext
        Clear-SetupPromptDocContext
        Remove-Variable -Name 'SetupHelpLauncher' -Scope Script -ErrorAction SilentlyContinue
        $script:SetupGuidancePanelVisible = $false
        Remove-Variable -Name 'SetupCurrentSectionMessage' -Scope Script -ErrorAction SilentlyContinue
        [Spectre.Console.AnsiConsole]::Answers.Clear()
        [Spectre.Console.AnsiConsole]::Keys.Clear()
        [Spectre.Console.AnsiConsole]::Output.Clear()
    }

    AfterEach {
        Clear-SetupWizardContext
        Clear-SetupPromptDocContext
        Remove-Variable -Name 'SetupHelpLauncher' -Scope Script -ErrorAction SilentlyContinue
        $script:SetupGuidancePanelVisible = $false
        Remove-Variable -Name 'SetupCurrentSectionMessage' -Scope Script -ErrorAction SilentlyContinue
        [Spectre.Console.AnsiConsole]::Answers.Clear()
        [Spectre.Console.AnsiConsole]::Keys.Clear()
        [Spectre.Console.AnsiConsole]::Output.Clear()
    }

    It 'shows one useful default guidance panel for every prompt type' {
        $script:guidancePanelCalls = @()
        Mock Write-SetupGuidance {
            $script:guidancePanelCalls += [pscustomobject]@{
                Header = $Header
                Lines = @($Lines)
            }
            $script:SetupGuidancePanelVisible = $true
        }

        [Spectre.Console.AnsiConsole]::Answers.Enqueue('One')
        Select-FromMenu -Title Choose -Items @('One', 'Two') | Should -Be 0
        [Spectre.Console.AnsiConsole]::Answers.Enqueue('typed value')
        Read-TextWithDefault -Prompt Value | Should -Be 'typed value'
        [Spectre.Console.AnsiConsole]::Answers.Enqueue('secret value')
        Read-SecretText -Prompt Secret | Should -Be 'secret value'
        Read-YesNo -Prompt Confirm | Should -BeTrue

        $script:guidancePanelCalls.Count | Should -Be 4
        $script:guidancePanelCalls[0].Lines -join ' ' | Should -Match 'arrow keys'
        $script:guidancePanelCalls[1].Lines -join ' ' | Should -Match 'requested value'
        $script:guidancePanelCalls[2].Lines -join ' ' | Should -Match 'masked while typing'
        $script:guidancePanelCalls[3].Lines -join ' ' | Should -Match 'Yes or No'
    }

    It 'shows the prompt title in the setup header when no section is active' {
        $script:setupDashboardMessages = @()
        Mock Write-SetupDashboard {
            $script:setupDashboardMessages += $Message
        }
        Mock Write-SetupGuidance {
            $script:SetupGuidancePanelVisible = $true
        }

        Write-SetupPromptFrame `
            -PromptText 'Select a deployment environment' `
            -PromptKind Menu `
            -PromptGuidanceLines @('Choose the environment to configure.')

        $script:setupDashboardMessages | Should -Be @('Select a deployment environment')
    }

    It 'shows the product mark, name and version when branding is requested' {
        $previousVersion = Get-Variable -Name 'ALM4DataverseVersion' -Scope Script -ErrorAction SilentlyContinue
        Mock Write-SetupConsoleBar { $false }
        try {
            $script:ALM4DataverseVersion = 'v1.2.3'
            Write-SetupDashboard -Message 'Choose setup type' -ShowProductBrand

            $renderedDashboard = [Spectre.Console.AnsiConsole]::Output -join "`n"
            $renderedDashboard | Should -Match '⢀⣠⣤⣶'
            $renderedDashboard | Should -Not -Match '∞'
            $renderedDashboard | Should -Not -Match '█'
            $renderedDashboard | Should -Match 'ALM4Dataverse'
            $renderedDashboard | Should -Match 'v1\.2\.3'
            $renderedDashboardLines = @($renderedDashboard -split "`n")
            $brandNameRows = @($renderedDashboardLines | Where-Object { $_ -match '\[bold\]ALM4Dataverse\[/\]' })
            $brandVersionRows = @($renderedDashboardLines | Where-Object { $_ -match '\[grey\]v1\.2\.3\[/\]' })
            $brandNameRows.Count | Should -Be 1
            $brandVersionRows.Count | Should -Be 1
            $brandNameRows[0] | Should -Match '\[bold green\].*⡜.*\[/\]    \[bold\]ALM4Dataverse\[/\]'
            $brandVersionRows[0] | Should -Match '\[bold green\].*⠐⣝.*\[/\]    \[grey\]v1\.2\.3\[/\]'
            $headerIndex = $renderedDashboard.IndexOf('ALM4Dataverse Setup - Choose setup type')
            $brandIconIndex = $renderedDashboard.IndexOf('⢀⣠⣤⣶')
            $brandNameRowIndex = [Array]::IndexOf($renderedDashboardLines, $brandNameRows[0])
            $brandVersionRowIndex = [Array]::IndexOf($renderedDashboardLines, $brandVersionRows[0])
            $headerLineIndex = -1
            for ($lineIndex = 0; $lineIndex -lt $renderedDashboardLines.Count; $lineIndex++) {
                if ($renderedDashboardLines[$lineIndex] -match 'ALM4Dataverse Setup - Choose setup type') {
                    $headerLineIndex = $lineIndex
                    break
                }
            }
            $brandNameIndex = $renderedDashboard.IndexOf('[bold]ALM4Dataverse[/]')
            $brandVersionIndex = $renderedDashboard.IndexOf('[grey]v1.2.3[/]')
            (
                $headerIndex -ge 0 -and
                $headerIndex -lt $brandIconIndex -and
                $brandIconIndex -lt $brandNameIndex -and
                $brandNameIndex -lt $brandVersionIndex -and
                ($brandVersionRowIndex - $brandNameRowIndex) -eq 2
            ) |
                Should -BeTrue
            $headerLineIndex | Should -BeGreaterOrEqual 0
            $renderedDashboardLines[$headerLineIndex + 1] | Should -Not -Be ''
        }
        finally {
            if ($null -eq $previousVersion) {
                Remove-Variable -Name 'ALM4DataverseVersion' -Scope Script -ErrorAction SilentlyContinue
            }
            else {
                $script:ALM4DataverseVersion = $previousVersion.Value
            }
        }
    }

    It 'places prompt content immediately below the product mark' {
        Mock Show-SetupPromptGuidance {
            [Spectre.Console.AnsiConsole]::MarkupLine('PROMPT CONTENT')
        }

        Write-SetupPromptFrame `
            -PromptText 'Choose setup type' `
            -PromptKind Menu `
            -ShowProductBrand

        $renderedLines = @(([Spectre.Console.AnsiConsole]::Output -join "`n") -split "`n")
        $logoLineIndex = -1
        for ($lineIndex = 0; $lineIndex -lt $renderedLines.Count; $lineIndex++) {
            if ($renderedLines[$lineIndex] -match '⠉⠙⠛') {
                $logoLineIndex = $lineIndex
            }
        }
        $contentLineIndex = [Array]::IndexOf($renderedLines, 'PROMPT CONTENT')

        ($logoLineIndex -ge 0) | Should -BeTrue
        $renderedLines[$logoLineIndex + 1] | Should -Be 'PROMPT CONTENT'
        ($contentLineIndex - $logoLineIndex) | Should -Be 1
    }

    It 'keeps the active section in the setup header when rendering a prompt' {
        $script:SetupCurrentSectionMessage = "BUILD validation for branch 'main'"
        $script:setupDashboardMessages = @()
        Mock Write-SetupDashboard {
            $script:setupDashboardMessages += $Message
        }
        Mock Write-SetupGuidance {
            $script:SetupGuidancePanelVisible = $true
        }

        Write-SetupPromptFrame -PromptText 'Enable BUILD validation?' -PromptKind YesNo

        $script:setupDashboardMessages | Should -Be @("BUILD validation for branch 'main'")
    }

    It 'starts a setup section when the console is redirected' {
        Mock Initialize-SpectreConsole {}
        Mock Write-SetupDashboard {}

        { Write-Section -Message 'Headless setup' } | Should -Not -Throw

        Should -Invoke Write-SetupDashboard -Times 1 -Exactly
    }

    It 'keeps one existing guidance panel when a nested menu preserves content' {
        $script:guidancePanelCalls = @()
        Mock Write-SetupGuidance {
            $script:guidancePanelCalls += [pscustomobject]@{
                Header = $Header
                Lines = @($Lines)
            }
            $script:SetupGuidancePanelVisible = $true
        }

        Write-SetupPromptFrame -PromptText Parent -PromptKind Menu -PromptGuidanceLines @('Parent guidance')
        Write-SetupPromptFrame `
            -PromptText Nested `
            -PromptKind Menu `
            -PromptGuidanceLines @('Nested guidance') `
            -PreserveExistingContent

        $script:guidancePanelCalls.Count | Should -Be 1
        $script:guidancePanelCalls[0].Lines | Should -Contain 'Parent guidance'
        $script:guidancePanelCalls[0].Lines | Should -Not -Contain 'Nested guidance'
    }

    It 'delegates bottom-row lookup and falls back when the console bar is unavailable' {
        Show-SetupStatusBarAtBottom -PromptKind Menu -SearchEnabled
        Clear-SetupStatusBarAtBottom
        Should -Invoke Write-SetupConsoleBar -Times 2 -Exactly -ParameterFilter {
            $AtBottom -and $RestoreCursorPosition
        }
        ([Spectre.Console.AnsiConsole]::Output -join "`n") | Should -Match 'Type=filter'
        ([Spectre.Console.AnsiConsole]::Output -join "`n") | Should -Match 'Esc=cancel'

        Set-SetupWizardContext -Title Test -StepNames @('Step') -CurrentStepIndex 0
        Show-SetupStatusBarAtBottom -PromptKind Text
        ([Spectre.Console.AnsiConsole]::Output -join "`n") | Should -Match 'Esc=back'
    }

    It 'renders diff navigation in the shared bottom status bar' {
        Show-SetupStatusBarAtBottom -PromptKind Diff -StatusDetail 'Rows 1-10 of 25'

        Should -Invoke Write-SetupConsoleBar -Times 1 -Exactly -ParameterFilter {
            $AtBottom -and $RestoreCursorPosition -and
            $Text -match 'Rows 1-10 of 25' -and
            $Text -match 'Up/Down=scroll'
        }
        $renderedStatusBar = [Spectre.Console.AnsiConsole]::Output -join "`n"
        $renderedStatusBar | Should -Match 'Rows 1-10 of 25'
        $renderedStatusBar | Should -Match 'Up/Down=scroll'
        $renderedStatusBar | Should -Match 'Enter/Q/Esc=close'
        $renderedStatusBar | Should -Match 'Ctrl\+C=exit'
    }

    It 'shows F1 help in prompt guidance and the status bar using the selected documentation ref' {
        Set-SetupWizardContext `
            -Title Setup `
            -StepNames @('Step') `
            -CurrentStepIndex 0 `
            -HelpDocRelativePath 'docs/setup/automated-setup.md' `
            -HelpRef 'selected-ref'
        $script:capturedHelpOverlay = $null
        Mock Write-SetupPanelBottomBorderOverlay {
            $script:capturedHelpOverlay = $MarkupText
        }

        Write-SetupGuidance -Header Help -Lines @('Use F1 to open the setup guide.')
        Write-SetupPromptFrame -PromptText Help -PromptKind Text
        Show-SetupStatusBarAtBottom -PromptKind Text

        $expectedHelpUrl = 'https://alm4dataverse.github.io/latest/setup/automated-setup/'
        Get-SetupActivePromptHelpUrl | Should -Be $expectedHelpUrl
        $script:capturedHelpOverlay | Should -Match 'F1 for help'
        $script:capturedHelpOverlay | Should -Not -Match '\[link='
        ([Spectre.Console.AnsiConsole]::Output -join "`n") | Should -Match 'F1=help'
    }

    It 'keeps section-level documentation available to prompts that preserve the guidance panel' {
        Write-Section `
            -Message 'Configure deployment environments' `
            -GuidanceLines @('Choose the deployment targets for this branch.') `
            -GuidanceDocRelativePath 'docs/setup/automated-setup.md' `
            -GuidanceRef 'selected-ref'
        $expectedHelpUrl = 'https://alm4dataverse.github.io/latest/setup/automated-setup/'

        Get-SetupActivePromptHelpUrl | Should -Be $expectedHelpUrl
        Write-SetupPromptFrame `
            -PromptText 'Target deployment environments' `
            -PromptKind Menu `
            -PreserveExistingContent
        Show-SetupStatusBarAtBottom -PromptKind Menu

        ([Spectre.Console.AnsiConsole]::Output -join "`n") | Should -Match 'F1=help'
    }

    It 'resumes synchronous and asynchronous prompts after F1 opens the active help URL' {
        Set-SetupWizardContext `
            -Title Setup `
            -StepNames @('Step') `
            -CurrentStepIndex 0 `
            -HelpDocRelativePath 'docs/config/alm-config.md' `
            -HelpRef 'selected-ref'
        Write-SetupPromptFrame -PromptText Help -PromptKind Text
        $expectedHelpUrl = 'https://alm4dataverse.github.io/latest/config/alm-config/'
        $script:openedHelpUrls = [System.Collections.Generic.List[string]]::new()
        $script:SetupHelpLauncher = [System.Action[string]]{
            param([string]$url)
            [void]$script:openedHelpUrls.Add($url)
        }
        $helpKey = [System.ConsoleKeyInfo]::new([char]0, [System.ConsoleKey]::F1, $false, $false, $false)
        $enterKey = [System.ConsoleKeyInfo]::new([char]13, [System.ConsoleKey]::Enter, $false, $false, $false)

        [Spectre.Console.AnsiConsole]::Keys.Enqueue($helpKey)
        [Spectre.Console.AnsiConsole]::Keys.Enqueue($enterKey)
        $syncKey = Invoke-SetupPromptWithEscapeNavigation -ScriptBlock {
            [Spectre.Console.AnsiConsole]::Console.Input.ReadKey($true)
        }
        $syncKey.Key | Should -Be ([System.ConsoleKey]::Enter)

        [Spectre.Console.AnsiConsole]::Keys.Enqueue($helpKey)
        [Spectre.Console.AnsiConsole]::Keys.Enqueue($enterKey)
        $asyncKey = Invoke-SetupPromptWithEscapeNavigation -ScriptBlock {
            [Spectre.Console.AnsiConsole]::Console.Input.ReadKeyAsync(
                $true,
                [System.Threading.CancellationToken]::None
            ).GetAwaiter().GetResult()
        }
        $asyncKey.Key | Should -Be ([System.ConsoleKey]::Enter)
        @($script:openedHelpUrls) | Should -Be @($expectedHelpUrl, $expectedHelpUrl)
        [Spectre.Console.AnsiConsole]::Keys.Count | Should -Be 0
    }

    It 'opens F1 help while a menu is visible and resumes selection' {
        $script:openedHelpUrls = [System.Collections.Generic.List[string]]::new()
        $script:SetupHelpLauncher = [System.Action[string]]{
            param([string]$url)
            [void]$script:openedHelpUrls.Add($url)
        }
        $helpKey = [System.ConsoleKeyInfo]::new([char]0, [System.ConsoleKey]::F1, $false, $false, $false)
        $enterKey = [System.ConsoleKeyInfo]::new([char]13, [System.ConsoleKey]::Enter, $false, $false, $false)
        [Spectre.Console.AnsiConsole]::Keys.Enqueue($helpKey)
        [Spectre.Console.AnsiConsole]::Keys.Enqueue($enterKey)
        [Spectre.Console.AnsiConsole]::Answers.Enqueue('One')

        Select-FromMenu `
            -Title Choose `
            -Items @('One', 'Two') `
            -PromptGuidanceLines @('Choose an option.') `
            -PromptGuidanceDocRelativePath 'docs/setup/automated-setup.md' `
            -PromptGuidanceRef 'selected-ref' | Should -Be 0

        $script:openedHelpUrls | Should -HaveCount 1
        $script:openedHelpUrls[0] |
            Should -Be 'https://alm4dataverse.github.io/latest/setup/automated-setup/'
        [Spectre.Console.AnsiConsole]::Keys.Count | Should -Be 0
    }

    It 'uses step-specific help pages and the wizard-selected ref' {
        $script:stepHelpContext = $null
        $script:helpWizardMenuCalls = 0
        Mock Select-FromMenu {
            $script:helpWizardMenuCalls++
            if ($script:helpWizardMenuCalls -eq 1) {
                return 0
            }
            return $null
        }
        $steps = @(
            [pscustomobject]@{
                Name = 'Edit configuration'
                HelpDocRelativePath = 'docs/config/alm-config.md'
                Action = {
                    $script:stepHelpContext = Get-SetupPromptHelpContext
                }
            }
        )

        {
            Invoke-SetupWizard `
                -Title Setup `
                -Steps $steps `
                -ApplyAction {} `
                -HelpDocRelativePath 'docs/setup/automated-setup.md' `
                -HelpRef 'selected-ref'
        } | Should -Throw '*Setup cancelled before changes were applied.*'

        $script:stepHelpContext.DocRelativePath | Should -Be 'docs/config/alm-config.md'
        $script:stepHelpContext.Ref | Should -Be 'selected-ref'
    }

    It 'maps markup-safe menu values and renders single-item choices as menus' {
        [Spectre.Console.AnsiConsole]::Answers.Enqueue('[[One]]')
        Select-FromMenu -Title Test -Items @('[One]', 'Two') | Should -Be 0

        $script:singleChoicePromptTypes = @()
        Mock Show-SetupPromptWithInterruptHandling {
            $script:singleChoicePromptTypes += $Prompt.GetType().Name
            return 'Continue'
        }

        Select-FromMenu -Title Test -Items @('Continue') | Should -Be 0
        @($script:singleChoicePromptTypes).Count | Should -Be 1
        $script:singleChoicePromptTypes[0] | Should -BeLike 'SelectionPrompt*'
        Select-FromMenu -Title Test -Items @() | Should -BeNullOrEmpty
    }

    It 'renders acknowledgement and apply actions as single-item menus' {
        $script:singleActionPromptTypes = @()
        Mock Show-SetupPromptWithInterruptHandling {
            $script:singleActionPromptTypes += $Prompt.GetType().Name
            return [string]$Prompt.Choices[0]
        }

        Wait-ForUserAcknowledgement -Message 'Continue setup'
        Confirm-SetupReviewAction

        @($script:singleActionPromptTypes).Count | Should -Be 2
        $script:singleActionPromptTypes | ForEach-Object { $_ | Should -BeLike 'SelectionPrompt*' }
    }

    It 'groups actions separately, applies semantic styles, and preserves item indexes' {
        $script:actionPromptChoices = @()
        Mock Show-SetupPromptWithInterruptHandling {
            $script:actionPromptChoices = @($Prompt.Choices)
            $script:actionPromptChoices | Where-Object { $_ -like '*Preview changes*' } | Select-Object -First 1
        }

        Select-FromMenu `
            -Title Test `
            -Items @('Configure branches, dev and deployment envs', 'Preview changes', 'Apply changes - Not ready', 'Exit without applying changes') `
            -ActionItems @('Preview changes', 'Apply changes - Not ready', 'Exit without applying changes') `
            -ActionSectionTitle '---' |
            Should -Be 1

        $script:actionPromptChoices[0] | Should -Be '[bold]Setup steps[/]'
        $script:actionPromptChoices[1] | Should -Be '[white]Configure branches, dev and deployment envs[/]'
        $script:actionPromptChoices[2] | Should -Be '[grey]---[/]'
        $script:actionPromptChoices[3] | Should -Be '[white]Preview changes[/]'
        $script:actionPromptChoices[4] | Should -Be '[bold springgreen2]Apply changes - Not ready[/]'
        $script:actionPromptChoices[5] | Should -Be '[grey]Exit without applying changes[/]'
    }

    It 'classifies common menu actions for consistent presentation' {
        Get-SetupMenuActionRole -Label 'Back to advanced settings' | Should -Be 'navigation'
        Get-SetupMenuActionRole -Label 'Cancel setup' | Should -Be 'navigation'
        Get-SetupMenuActionRole -Label 'Exit without applying changes' | Should -Be 'navigation'
        Get-SetupMenuActionRole -Label 'Add a data entry' | Should -Be 'primary'
        Get-SetupMenuActionRole -Label 'Next step' | Should -Be 'primary'
        Get-SetupMenuActionRole -Label 'Done' | Should -Be 'primary'
        Get-SetupMenuActionRole -Label 'Remove a branch mapping' | Should -Be 'destructive'
        Get-SetupMenuActionRole -Label 'Choose a configuration' | Should -Be 'secondary'
    }

    It 'recognizes supported table row actions and rejects malformed results' {
        $selection = [pscustomobject]@{ Kind = 'RowAction'; Index = '2'; Action = 'MoveDown' }
        $rowAction = Get-SetupMenuRowAction -Selection $selection

        $rowAction.Index | Should -Be 2
        $rowAction.Action | Should -Be 'MoveDown'
        Get-SetupMenuRowAction -Selection 2 | Should -BeNullOrEmpty
        {
            Get-SetupMenuRowAction -Selection ([pscustomobject]@{ Kind = 'RowAction'; Index = -1; Action = 'Remove' })
        } | Should -Throw '*valid index and supported action*'
    }

    It 'uses Spectre multi-selection and returns selected labels with cancellation state' {
        $script:capturedMultiSelectionPrompt = $null
        $script:multiSelectionPreservedResult = $false
        Mock Show-SetupPromptWithInterruptHandling {
            $script:capturedMultiSelectionPrompt = $Prompt
            $script:multiSelectionPreservedResult = [bool]$PreserveResultObject
            [pscustomobject]@{ Value = [string[]]@('Second') }
        }

        $selection = Select-MultipleFromMenu `
            -Title 'Choose environments' `
            -Items @('First', 'Second') `
            -SelectedItems @('First')

        $selection.Items | Should -Be @('Second')
        $selection.Cancelled | Should -BeFalse
        $script:multiSelectionPreservedResult | Should -BeTrue
        $script:capturedMultiSelectionPrompt.GetType().Name | Should -BeLike 'MultiSelectionPrompt*'
        $script:capturedMultiSelectionPrompt.Choices | Should -Be @('First', 'Second')
        $script:capturedMultiSelectionPrompt.SelectedChoices | Should -Be @('First')
        $script:capturedMultiSelectionPrompt.InstructionsText | Should -Match 'space.*toggle'
        $script:capturedMultiSelectionPrompt.Required | Should -BeFalse
    }

    It 'keeps the existing multi-selection on Escape and rejects ambiguous choices' {
        Mock Show-SetupPromptWithInterruptHandling { $null }
        $selection = Select-MultipleFromMenu `
            -Title 'Choose environments' `
            -Items @('First', 'Second') `
            -SelectedItems @('First')
        $selection.Items | Should -Be @('First')
        $selection.Cancelled | Should -BeTrue
        { Resolve-SetupMultiSelectionChoice -Items @('Same', 'Same') } | Should -Throw '*labels must be unique*'
        { Resolve-SetupMultiSelectionChoice -Items @('First') -SelectedItems @('Unknown') } | Should -Throw '*not present*'
    }

    It 'clears assignments when an accepted multi-selection object holds an empty result' {
        Mock Show-SetupPromptWithInterruptHandling {
            [pscustomobject]@{ Value = [string[]]@() }
        }

        $selection = Select-MultipleFromMenu `
            -Title 'Choose environments' `
            -Items @('First', 'Second') `
            -SelectedItems @('First')

        @($selection.Items).Count | Should -Be 0
        $selection.Cancelled | Should -BeFalse
    }

    It 'preserves an empty prompt result object instead of enumerating it to null' {
        Mock Invoke-SetupPromptWithEscapeNavigation {
            & $ScriptBlock @ArgumentList
        }
        # Stands in for a Spectre multi-selection prompt that accepted no choices.
        $prompt = [pscustomobject]@{}
        $prompt | Add-Member -MemberType ScriptMethod -Name ShowAsync -Value {
            [System.Threading.Tasks.Task]::FromResult([System.Collections.Generic.List[string]]::new())
        }

        $result = Show-SetupPromptWithInterruptHandling -Prompt $prompt -PreserveResultObject

        $null -ne $result | Should -BeTrue
        @($result.Value).Count | Should -Be 0
    }

    It 'renders multiple ordered menu sections and preserves item indexes' {
        $script:sectionPromptChoices = @()
        Mock Show-SetupPromptWithInterruptHandling {
            $script:sectionPromptChoices = @(
                $Prompt.Choices | ForEach-Object { $Prompt.Converter.Invoke([string]$_) }
            )
            $Prompt.Choices |
                Where-Object {
                    [string]$_ -like '__ALM4DATAVERSE_MENU_ITEM_*' -and
                    $Prompt.Converter.Invoke([string]$_) -like '*Configured record*'
                } |
                Select-Object -First 1
        }

        Select-FromMenu `
            -Title Test `
            -Items @('Add record', 'Configured record', 'Done') `
            -MenuSections @(
                [pscustomobject]@{ Title = 'Add'; StartIndex = 0; ItemCount = 1; IsAction = $true }
                [pscustomobject]@{ Title = 'Configured records'; StartIndex = 1; ItemCount = 1; IsAction = $false }
                [pscustomobject]@{ Title = 'More options'; StartIndex = 2; ItemCount = 1; IsAction = $true }
            ) |
            Should -Be 1

        $script:sectionPromptChoices | Should -Be @(
            '[bold]Add[/]'
            '[bold springgreen2]Add record[/]'
            '[bold]Configured records[/]'
            '[white]Configured record[/]'
            '[bold]More options[/]'
            '[bold springgreen2]Done[/]'
        )
    }

    It 'renders selectable menu rows as a table between actions' {
        $script:sectionPromptChoices = @()
        Mock Show-SetupPromptWithInterruptHandling {
            $script:sectionPromptChoices = @(
                $Prompt.Choices | ForEach-Object { $Prompt.Converter.Invoke([string]$_) }
            )
            $Prompt.Choices |
                Where-Object { $Prompt.Converter.Invoke([string]$_) -like '*Categories*' } |
                Select-Object -First 1
        }

        Select-FromMenu `
            -Title Test `
            -Items @('Add record', 'categories (contoso_category) -> data/categories | removal: Delete | depends on: Independent', 'Done') `
            -MenuSections @(
                [pscustomobject]@{ Title = 'Add'; StartIndex = 0; ItemCount = 1; IsAction = $true }
                [pscustomobject]@{
                    Title = 'Configured data'
                    StartIndex = 1
                    ItemCount = 1
                    IsAction = $false
                    Columns = @('Job', 'Table', 'Folder')
                    Rows = @([pscustomobject]@{ Cells = @('categories', 'contoso_category', 'data/categories') })
                }
                [pscustomobject]@{ Title = 'More options'; StartIndex = 2; ItemCount = 1; IsAction = $true }
            ) |
            Should -Be 1

        ($script:sectionPromptChoices -join "`n") | Should -Match '\[bold\]Configured data\[/\][\s\S]*Job\s+\|\s+Table\s+\|\s+Folder'
        ($script:sectionPromptChoices -join "`n") | Should -Match '\[white\]categories\s+\|\s+contoso_category\s+\|\s+data/categories\[/\]'
    }

    It 'keeps distinct rows independently selectable when their console labels are truncated' {
        $script:sectionPromptChoices = @()
        Mock Show-SetupPromptWithInterruptHandling {
            $script:sectionPromptChoices = @(
                $Prompt.Choices | ForEach-Object { $Prompt.Converter.Invoke([string]$_) }
            )
            $Prompt.Choices |
                Where-Object { $Prompt.Converter.Invoke([string]$_) -like '*option #2*' } |
                Select-Object -First 1
        }
        $firstPath = 'a-very-long-common-selection-label-prefix-first'
        $secondPath = 'a-very-long-common-selection-label-prefix-second'

        Select-FromMenu `
            -Title Test `
            -Items @($firstPath, $secondPath) `
            -MenuSections @(
                [pscustomobject]@{
                    Title = 'Configured files'
                    StartIndex = 0
                    ItemCount = 2
                    Columns = @('Repository path')
                    Rows = @(
                        [pscustomobject]@{ Cells = @($firstPath) }
                        [pscustomobject]@{ Cells = @($secondPath) }
                    )
                }
            ) |
            Should -Be 1

        $script:sectionPromptChoices | Should -HaveCount 2
        $script:sectionPromptChoices[0] | Should -Match '\(option #1\)'
        $script:sectionPromptChoices[1] | Should -Match '\(option #2\)'
    }

    It 'returns the selected index when sectioned menu items have duplicate labels' {
        Mock Show-SetupPromptWithInterruptHandling {
            $Prompt.Choices |
                Where-Object { [string]$_ -eq '__ALM4DATAVERSE_MENU_ITEM_1' } |
                Select-Object -First 1
        }

        Select-FromMenu `
            -Title Test `
            -Items @('Same label', 'Same label') `
            -MenuSections @(
                [pscustomobject]@{
                    Title = 'Configured items'
                    StartIndex = 0
                    ItemCount = 2
                    Columns = @('Name')
                    Rows = @(
                        [pscustomobject]@{ Cells = @('Same label') }
                        [pscustomobject]@{ Cells = @('Same label') }
                    )
                }
            ) |
            Should -Be 1
    }

    It 'renders read-only form fields with direct edit choices' {
        $script:sectionPromptChoices = @()
        Mock Show-SetupPromptWithInterruptHandling {
            $script:sectionPromptChoices = @(
                $Prompt.Choices | ForEach-Object { $Prompt.Converter.Invoke([string]$_) }
            )
            $Prompt.Choices |
                Where-Object { $Prompt.Converter.Invoke([string]$_) -like '*Enabled*' } |
                Select-Object -First 1
        }

        Select-FromMenu `
            -Title Test `
            -Items @('Enabled: $true') `
            -MenuSections @(
                [pscustomobject]@{
                    Title = 'Settings'
                    StartIndex = 0
                    ItemCount = 1
                    Layout = 'Form'
                    Columns = @('Field', 'Value')
                    Rows = @([pscustomobject]@{ Cells = @('Enabled', '$true') })
                }
            ) |
            Should -Be 0

        ($script:sectionPromptChoices -join "`n") | Should -Match '\[white\]Enabled\s+\|\s+\$true\s+\|\s+Edit\s+\[/\]'
    }

    It 'renders tree choices with nested console markers and preserves their indexes' {
        $script:sectionPromptChoices = @()
        Mock Show-SetupPromptWithInterruptHandling {
            $script:sectionPromptChoices = @(
                $Prompt.Choices | ForEach-Object { $Prompt.Converter.Invoke([string]$_) }
            )
            $Prompt.Choices |
                Where-Object { $Prompt.Converter.Invoke([string]$_) -like '*DEV: Dev-main*' } |
                Select-Object -First 1
        }

        Select-FromMenu `
            -Title Test `
            -Items @('main', 'DEV: Dev-main - Long configuration summary') `
            -ItemStyles @{ main = 'magenta' } `
            -MenuSections @(
                [pscustomobject]@{
                    Title = 'Branches and environments'
                    StartIndex = 0
                    ItemCount = 2
                    Layout = 'Tree'
                    Rows = @(
                        [pscustomobject]@{ Depth = 1; Icon = 'branch'; Marker = '├'; Actions = @() }
                        [pscustomobject]@{
                            Depth = 2
                            Icon = 'environment'
                            Marker = '>'
                            ConsoleLabel = 'DEV: Dev-main'
                            Actions = @()
                        }
                    )
                }
            ) |
            Should -Be 1

        ($script:sectionPromptChoices -join "`n") | Should -Match '\[magenta\]\s{2}├ main\[/\]'
        ($script:sectionPromptChoices -join "`n") | Should -Match '\s+> DEV: Dev-main'
        ($script:sectionPromptChoices -join "`n") | Should -Not -Match 'Long configuration summary'
    }

    It 'rejects menu sections that do not cover every item' {
        {
            Select-FromMenu `
                -Title Test `
                -Items @('One', 'Two') `
                -MenuSections @([pscustomobject]@{ Title = 'Only one'; StartIndex = 0; ItemCount = 1 })
        } | Should -Throw '*cover every item*'
    }

    It 'rejects table sections whose rows do not match their columns and choices' {
        {
            Resolve-SetupMenuSection `
                -Items @('One', 'Two') `
                -MenuSections @(
                    [pscustomobject]@{
                        Title = 'Table'
                        StartIndex = 0
                        ItemCount = 2
                        Columns = @('Name', 'Type')
                        Rows = @([pscustomobject]@{ Cells = @('One') })
                    }
                )
        } | Should -Throw '*one cell for each column*'
    }

    It 'rejects form sections that do not define a field and value column' {
        {
            Resolve-SetupMenuSection `
                -Items @('One') `
                -MenuSections @(
                    [pscustomobject]@{
                        Title = 'Form'
                        StartIndex = 0
                        ItemCount = 1
                        Layout = 'Form'
                        Columns = @('Field')
                        Rows = @([pscustomobject]@{ Cells = @('One') })
                    }
                )
        } | Should -Throw '*exactly two columns*'
    }

    It 'validates nested tree sections and their row actions' {
        $section = Resolve-SetupMenuSection `
            -Items @('main', 'DEV: Dev-main') `
            -MenuSections @(
                [pscustomobject]@{
                    Title = 'Branches'
                    StartIndex = 0
                    ItemCount = 2
                    Layout = 'Tree'
                    Rows = @(
                        [pscustomobject]@{
                            Depth = 1
                            Icon = 'branch'
                            Actions = @([pscustomobject]@{ Name = 'Remove' })
                        }
                        [pscustomobject]@{ Depth = 2; Icon = 'environment' }
                    )
                }
            )

        $section[0].Layout | Should -Be 'Tree'
        $section[0].Rows[0].Depth | Should -Be 1
        $section[0].Rows[0].Icon | Should -Be 'branch'
        $section[0].Rows[0].Actions.Name | Should -Contain 'Remove'
        $section[0].Rows[1].Depth | Should -Be 2
    }

    It 'rejects tree sections that skip a hierarchy depth' {
        {
            Resolve-SetupMenuSection `
                -Items @('main', 'Dataverse values') `
                -MenuSections @(
                    [pscustomobject]@{
                        Title = 'Branches'
                        StartIndex = 0
                        ItemCount = 2
                        Layout = 'Tree'
                        Rows = @(
                            [pscustomobject]@{ Depth = 1 }
                            [pscustomobject]@{ Depth = 3 }
                        )
                    }
                )
        } | Should -Throw '*contiguous hierarchy depths*'
    }

    It 'highlights the selected choice with bold white text on a blue background' {
        $script:menuHighlightStyle = $null
        Mock Show-SetupPromptWithInterruptHandling {
            $script:menuHighlightStyle = $Prompt.HighlightStyle
            return [string]$Prompt.Choices[0]
        }

        Select-FromMenu -Title Test -Items @('Only choice') | Should -Be 0

        $script:menuHighlightStyle.ToMarkup() | Should -Be 'bold white on blue'
    }

    It 'dims unavailable choices and preserves their item indexes' {
        $script:dimPromptChoices = @()
        Mock Show-SetupPromptWithInterruptHandling {
            $script:dimPromptChoices = @($Prompt.Choices)
            $script:dimPromptChoices | Where-Object { $_ -like '*Locked step*' } | Select-Object -First 1
        }

        Select-FromMenu `
            -Title Test `
            -Items @('Available step', 'Locked step') `
            -DimItems @('Locked step') |
            Should -Be 1

        $script:dimPromptChoices | Should -Be @('[white]Available step[/]', '[grey]Locked step[/]')
    }

    It 'styles nested item levels and lets dim choices take precedence' {
        $script:styledPromptChoices = @()
        Mock Show-SetupPromptWithInterruptHandling {
            $script:styledPromptChoices = @($Prompt.Choices)
            $script:styledPromptChoices | Where-Object { $_ -like '*Locked step*' } | Select-Object -First 1
        }

        Select-FromMenu `
            -Title Test `
            -Items @('main', '  DEV: Dev-main', 'Locked step') `
            -ItemStyles @{
                'main' = 'bold white'
                'Locked step' = 'bold white'
            } `
            -DimItems @('Locked step') |
            Should -Be 2

        $script:styledPromptChoices | Should -Be @(
            '[bold white]main[/]'
            '  DEV: Dev-main'
            '[grey]Locked step[/]'
        )
    }

    It 'supports searchable menus and requests back navigation from later wizard steps' {
        $items = @(1..10 | ForEach-Object { "Item $_" })
        [Spectre.Console.AnsiConsole]::Answers.Enqueue('Item 10')
        Select-FromMenu -Title Test -Items $items | Should -Be 9

        Set-SetupWizardContext -Title Test -StepNames @('First', 'Second') -CurrentStepIndex 1
        $script:laterStepPromptChoices = @()
        Mock Show-SetupPromptWithInterruptHandling {
            $script:laterStepPromptChoices = @($Prompt.Choices)
            return 'One'
        }
        Select-FromMenu -Title Test -Items @('One', 'Two') | Should -Be 0
        $script:laterStepPromptChoices | Should -Be @('[white]One[/]', '[white]Two[/]')
    }

    It 'avoids escaped brackets in searchable menu choices that Spectre would reparse as markup' {
        $items = @(1..9 | ForEach-Object { "Item $_" }) + @('[Bracketed] item')
        $script:searchablePromptChoices = @()
        $script:searchablePromptEnabled = $false
        Mock Show-SetupPromptWithInterruptHandling {
            $script:searchablePromptEnabled = [bool]$Prompt.SearchEnabled
            $script:searchablePromptChoices = @($Prompt.Choices)
            return $script:searchablePromptChoices[-1]
        }

        Select-FromMenu -Title Test -Items $items | Should -Be 9

        $script:searchablePromptEnabled | Should -BeTrue
        $script:searchablePromptChoices[-1] | Should -Be '[white]［Bracketed］ item[/]'
        @($script:searchablePromptChoices | Where-Object { $_.Contains('[[') -or $_.Contains(']]') }).Count | Should -Be 0
    }

    It 'routes Escape from menus and every prompt type to the setup menu' {
        $originalConsole = [Spectre.Console.AnsiConsole]::Console
        Set-SetupWizardContext -Title Test -StepNames @('First') -CurrentStepIndex 0
        $escapeKey = [System.ConsoleKeyInfo]::new([char]0, [System.ConsoleKey]::Escape, $false, $false, $false)

        [Spectre.Console.AnsiConsole]::Keys.Enqueue($escapeKey)
        { Select-FromMenu -Title Test -Items @('One', 'Two') } | Should -Throw '*__ALM4DATAVERSE_WIZARD_BACK__*'

        [Spectre.Console.AnsiConsole]::Keys.Enqueue($escapeKey)
        { Read-TextWithDefault -Prompt Text } | Should -Throw '*__ALM4DATAVERSE_WIZARD_BACK__*'

        [Spectre.Console.AnsiConsole]::Keys.Enqueue($escapeKey)
        { Read-TextWithDefault -Prompt Text -DefaultValue Default } | Should -Throw '*__ALM4DATAVERSE_WIZARD_BACK__*'

        [Spectre.Console.AnsiConsole]::Keys.Enqueue($escapeKey)
        { Read-SecretText -Prompt Secret } | Should -Throw '*__ALM4DATAVERSE_WIZARD_BACK__*'

        [Spectre.Console.AnsiConsole]::Keys.Enqueue($escapeKey)
        { Read-YesNo -Prompt Confirm } | Should -Throw '*__ALM4DATAVERSE_WIZARD_BACK__*'

        [object]::ReferenceEquals([Spectre.Console.AnsiConsole]::Console, $originalConsole) | Should -BeTrue
        [Spectre.Console.AnsiConsole]::Keys.Count | Should -Be 0
    }

    It 'cancels a prompt when Escape is pressed before the navigation menu exists' {
        $escapeKey = [System.ConsoleKeyInfo]::new([char]0, [System.ConsoleKey]::Escape, $false, $false, $false)
        [Spectre.Console.AnsiConsole]::Keys.Enqueue($escapeKey)

        { Read-TextWithDefault -Prompt Text } | Should -Throw '*Setup cancelled by user.*'
    }

    It 'returns to the wizard menu when Escape is pressed inside a step prompt' {
        $script:escapeWizardSelectionCalls = 0
        $script:escapeKey = [System.ConsoleKeyInfo]::new([char]0, [System.ConsoleKey]::Escape, $false, $false, $false)
        Mock Select-FromMenu {
            $script:escapeWizardSelectionCalls++
            if ($script:escapeWizardSelectionCalls -eq 1) {
                return 0
            }
            return $null
        }
        $steps = @(
            [pscustomobject]@{
                Name = 'First'
                Action = {
                    [Spectre.Console.AnsiConsole]::Keys.Enqueue($script:escapeKey)
                    Read-TextWithDefault -Prompt Value | Out-Null
                }
            }
        )

        { Invoke-SetupWizard -Title Setup -Steps $steps -ApplyAction {} } |
            Should -Throw '*Setup cancelled before changes were applied.*'

        $script:escapeWizardSelectionCalls | Should -Be 2
        [Spectre.Console.AnsiConsole]::Keys.Count | Should -Be 0
    }

    It 'cancels setup when Escape has no parent menu' {
        $escapeKey = [System.ConsoleKeyInfo]::new([char]0, [System.ConsoleKey]::Escape, $false, $false, $false)
        [Spectre.Console.AnsiConsole]::Keys.Enqueue($escapeKey)
        $steps = @(
            [pscustomobject]@{ Name = 'First'; Action = {} }
        )

        { Invoke-SetupWizard -Title Setup -Steps $steps -ApplyAction {} } |
            Should -Throw '*Setup cancelled before changes were applied.*'
    }

    It 'cancels a linear wizard at its first step when there is no previous menu' {
        $escapeKey = [System.ConsoleKeyInfo]::new([char]0, [System.ConsoleKey]::Escape, $false, $false, $false)
        $steps = @(
            [pscustomobject]@{
                Name = 'First'
                Action = {
                    [Spectre.Console.AnsiConsole]::Keys.Enqueue($escapeKey)
                    Read-TextWithDefault -Prompt Value | Out-Null
                }
            }
        )

        { Invoke-SetupWizard -Title Setup -Steps $steps } |
            Should -Throw '*Setup cancelled by user.*'
    }

    It 'preserves secret whitespace, trims text, honors defaults and allows explicitly empty input' {
        [Spectre.Console.AnsiConsole]::Answers.Enqueue(' fake-secret ')
        Read-SecretText -Prompt Secret | Should -Be ' fake-secret '
        [Spectre.Console.AnsiConsole]::Answers.Enqueue('  text  ')
        Read-TextWithDefault -Prompt Text | Should -Be text
        Read-TextWithDefault -Prompt Text -DefaultValue Default | Should -Be Default
        [Spectre.Console.AnsiConsole]::Answers.Enqueue('')
        Read-SecretText -Prompt Secret -AllowEmpty | Should -Be ''
        [Spectre.Console.AnsiConsole]::Answers.Enqueue('')
        Read-TextWithDefault -Prompt Text -AllowEmpty | Should -Be ''
        Read-YesNo -Prompt Confirm | Should -BeTrue
        Read-YesNo -Prompt Confirm -DefaultNo | Should -BeFalse
    }

    It 'renders escaped metrics, documentation links and completion summary values' {
        $columns = New-SpectreMetricColumn -Cards @(@{ Label = '[Count]'; Value = '3'; Detail = 'detail'; AccentColor = 'green' }, [pscustomobject]@{ Label = 'Other'; Value = '4'; Detail = ''; AccentColor = 'yellow' })
        $columns.Items.Count | Should -Be 2
        $columns.Items[0].Content.ToString() | Should -Match '\[\[Count\]\]'
        Write-SetupGuidance -Header Guidance -Lines @('Read [this]', '') -DocRelativePath docs/config/alm-config.md -Ref main
        (Get-SetupPromptDocContext).Ref | Should -Be main
        Show-SetupCompletionScreen -Heading Done -AccessLabel Repository -AccessUrl https://example.com -SummaryValues @{ Repository = 'repo' } -NextStepLinks @('https://one.example.com', @{ Url = 'https://two.example.com'; Description = 'Two' }, [pscustomobject]@{ Url = 'https://three.example.com'; Text = 'Three' })
        ([Spectre.Console.AnsiConsole]::Output | Out-String) | Should -Match 'https://three.example.com'
    }

    It 'names the page behind every setup help link' {
        $unnamed = @(
            Get-ChildItem (Join-Path $repoRoot 'setup'), (Join-Path $repoRoot 'setup-github.ps1'), (Join-Path $repoRoot 'setup-azdo.ps1') -Filter '*.ps1' -Recurse |
                ForEach-Object { [regex]::Matches((Get-Content $_.FullName -Raw), "'docs/(?<page>[a-z0-9/-]+)\.md") } |
                ForEach-Object { $_.Groups['page'].Value } |
                Sort-Object -Unique |
                Where-Object { (Get-SetupHelpLinkLabel -Url "https://alm4dataverse.github.io/v1.2.3/$_/#section") -notlike 'Learn more: *' }
        )
        $unnamed | Should -BeNullOrEmpty
        Get-SetupHelpLinkLabel -Url 'https://github.com/example/fork/blob/main/docs/usage/deploying.md#start' | Should -Be 'Learn more: DEPLOY'
        Get-SetupHelpLinkLabel -Url 'https://example.invalid/other' | Should -Be 'Learn more in the documentation'
    }

    It 'explains every step on both setup maps' {
        foreach ($path in @('setup-github.ps1', 'setup-azdo.ps1', 'setup/github/branch-aware-setup.ps1', 'setup/azdo/branch-aware-setup.ps1')) {
            $source = Get-Content (Join-Path $repoRoot $path) -Raw
            foreach ($match in [regex]::Matches($source, "Name = '(?<name>(?:Configure|Define|Choose|Preview) [^']+|Select (?:cloud|shared [^']+))'")) {
                $name = $match.Groups['name'].Value
                if ($name -eq 'Configure job runners') { continue }
                Get-SetupStepHelpText -Name $name | Should -Not -BeNullOrEmpty -Because "$name appears in $path"
            }
        }
        Get-SetupStepHelpText -Name 'Configure solutions' | Should -Not -Match 'Optional'
    }

    It 'points a new setup to its quickstart and an existing setup to the step guide' {
        $script:existingSetupMode = $false
        try {
            Get-SetupMainHelpDocPath -Platform github | Should -Match 'quickstart-github'
            Get-SetupMainHelpDocPath -Platform azdo | Should -Match 'quickstart-azdo'
            Get-SetupWizardIntroduction -HelpDocRelativePath (Get-SetupMainHelpDocPath -Platform azdo) | Should -Not -BeNullOrEmpty
            $script:existingSetupMode = $true
            Get-SetupMainHelpDocPath -Platform github | Should -Match 'automated-setup'
            Get-SetupWizardIntroduction -HelpDocRelativePath (Get-SetupMainHelpDocPath -Platform github) | Should -Be ''
        }
        finally { Remove-Variable existingSetupMode -Scope Script }
    }

    It 'lists setup pull requests before the first release steps and explains each one' {
        $steps = @(Get-SetupFirstReleaseNextStep -PublishResult @(
                [pscustomobject]@{ Mode = 'Direct'; TargetBranch = 'dev'; PullRequestUrl = '' }
                [pscustomobject]@{ Mode = 'PullRequest'; TargetBranch = 'main'; PullRequestUrl = 'https://example.invalid/pull/1' }
            ))
        $steps.Count | Should -Be 5
        $steps[0].Url | Should -Be 'https://example.invalid/pull/1'
        @($steps.Label)[2] | Should -Be 'Run EXPORT'
        @($steps | Where-Object { [string]::IsNullOrWhiteSpace($_.Detail) -or [string]::IsNullOrWhiteSpace($_.Url) }).Count | Should -Be 0
        Show-SetupCompletionScreen -Heading Done -AccessLabel Repository -AccessUrl https://example.com -NextStepLinks $steps
        ([Spectre.Console.AnsiConsole]::Output | Out-String) | Should -Match 'Then sign in to test as an ordinary user'
        @(Get-SetupFirstReleaseNextStep).Count | Should -Be 4
    }

    It 'retries a failed operation once and preserves its successful result' {
        Mock Select-FromMenu { 0 }
        $state = @{ Attempts = 0 }
        $result = Invoke-WithErrorHandling -OperationName Test -ScriptBlock {
            $state.Attempts++
            if ($state.Attempts -eq 1) { throw 'Temporary failure' }
            42
        }
        $result | Should -Be 42
        $state.Attempts | Should -Be 2
    }

    It 'rethrows without prompting when the run is headless' {
        $script:headlessMode = $true
        Mock Select-FromMenu { throw 'A headless run must not show the retry menu.' }
        try {
            { Invoke-WithErrorHandling -OperationName Test -ScriptBlock { throw 'Unattended failure' } } |
                Should -Throw '*Unattended failure*'
            Should -Invoke Select-FromMenu -Times 0 -Exactly
        }
        finally {
            Remove-Variable -Name headlessMode -Scope Script -ErrorAction SilentlyContinue
        }
    }

    It 'summarizes pending configuration, authentication mix and distinct service accounts' -ForEach @(
        @{ AuthTypes = @('WIF', 'Secret'); ExpectedMix = 'Mixed' }
        @{ AuthTypes = @('WIF'); ExpectedMix = 'WIF' }
        @{ AuthTypes = @('Secret'); ExpectedMix = 'Secret' }
        @{ AuthTypes = @(); ExpectedMix = 'Unassigned' }
    ) {
        $environments = @($AuthTypes | ForEach-Object {
            [pscustomobject]@{ Credentials = [pscustomobject]@{ AuthType = $_ }; ServiceAccountUPN = 'service@example.com'; ConfigurationPending = $false }
        })
        $environments += [pscustomobject]@{ Credentials = $null; ServiceAccountUPN = ''; ConfigurationPending = $true }
        Mock Show-SpectreMetricCard {}
        Show-EnvironmentConfigurationOverview -EnvironmentConfigurations $environments
        Should -Invoke Show-SpectreMetricCard -Times 1 -Exactly -ParameterFilter {
            ($Cards | Where-Object Label -eq 'Auth mode').Value -eq $ExpectedMix -and
            ($Cards | Where-Object Label -eq 'Pending setup').Value -eq '1'
        }
    }

    It 'selects only a distinct deployment environment as BUILD baseline' {
        $build = [pscustomobject]@{ ShortName = 'Build'; FriendlyName = 'Validation'; Url = 'https://build.example.com' }
        $target = [pscustomobject]@{ ShortName = 'TEST'; FriendlyName = 'Test'; Url = 'https://test.example.com' }
        Mock Select-FromMenu { 1 }
        Select-BuildValidationBaselineEnvironment -DeploymentEnvironments @($build, $target, $target) -ExcludedEnvironmentName Build -ExcludedEnvironmentUrl $build.Url | Should -Be '@TEST'
        Select-BuildValidationBaselineEnvironment -DeploymentEnvironments @() | Should -Be ''
        Should -Invoke Select-FromMenu -Times 1 -Exactly -ParameterFilter { $Items.Count -eq 3 }
    }
}

Describe 'Setup repository change review' {
    BeforeEach {
        Mock Initialize-SpectreConsole {}
        Mock Write-SetupConsoleBar { $false }
        Mock Show-SetupFileChangeSummary {}
        [Spectre.Console.AnsiConsole]::Output.Clear()
    }

    AfterEach {
        [Spectre.Console.AnsiConsole]::Output.Clear()
    }

    It 'omits completed actions and groups the unified preview by repository context' {
        $plan = Get-SetupReviewActionPlan -ResourceChanges @(
            [pscustomobject]@{ Action = 'Create'; Resource = 'GitHub environment'; Target = 'owner/repo/PROD'; Details = 'Create the missing production environment.' }
            [pscustomobject]@{ Action = 'Optional'; Resource = 'Shared repository backup branch'; Target = 'owner/shared' }
            [pscustomobject]@{ Action = 'Already applied'; Resource = 'Entra app registration'; Target = 'example-app' }
            [pscustomobject]@{ Action = 'Review'; Resource = 'GitHub OIDC setting'; Target = 'owner/repo' }
        ) -PublicationTarget ([pscustomobject]@{
            RepositoryName = 'owner/repo'
            RepositoryUrl = 'https://github.com/owner/repo'
        })

        $plan.ActionCount | Should -Be 1
        $plan.OptionalActionCount | Should -Be 1
        $plan.AlreadyAppliedItems.Count | Should -Be 1
        $plan.ReviewOnlyCount | Should -Be 1
        @($plan.Items | Where-Object { $_.Action -eq 'Already applied' }).Count | Should -Be 0
        ($plan.Items | Where-Object { $_.Action -eq 'Optional' }).IsOptionalAction | Should -BeTrue
        ($plan.Items | Where-Object { $_.Action -eq 'Create' }).Summary | Should -Be 'Create the missing production environment.'
        ($plan.Items | Where-Object { $_.Action -eq 'Create' }).Type | Should -Be 'Environment'
        ($plan.Items | Where-Object { $_.Action -eq 'Create' }).Icon | Should -Be 'environment'
        ($plan.Items | Where-Object { $_.Action -eq 'Create' }).DisplayName | Should -Be 'GitHub environment PROD'
        $plan.Groups.Count | Should -Be 2
        ($plan.Groups | Where-Object Name -eq 'GitHub repository: owner/repo').Targets.Count | Should -Be 2
        ($plan.Groups | Where-Object Name -eq 'GitHub repository: owner/shared').Icon | Should -Be 'repo'
    }

    It 'nests Azure DevOps changes beneath their project or repository context' {
        $plan = Get-SetupReviewActionPlan `
            -ResourceChanges @(
                [pscustomobject]@{ Action = 'Create'; Resource = 'Azure DevOps variable group'; Target = 'Example project/Environment-PROD' }
                [pscustomobject]@{ Action = 'Update'; Resource = 'Azure DevOps YAML pipeline'; Target = 'Example project/BUILD' }
                [pscustomobject]@{ Action = 'Authorize'; Resource = 'Azure DevOps pipeline repository permission'; Target = 'Example project/ALM4Dataverse/BUILD' }
            ) `
            -FileChanges @([pscustomobject]@{ Path = 'pipelines/BUILD.yml'; Status = 'Modified' }) `
            -PublicationTarget ([pscustomobject]@{
                RepositoryName = 'example-org/Example project/contoso-dataverse'
                RepositoryUrl = 'https://dev.azure.com/example-org/Example%20project/_git/contoso-dataverse'
                ProjectUrl = 'https://dev.azure.com/example-org/Example%20project'
                TargetBranch = 'main'
                Publication = 'Commit directly to main.'
            })

        ($plan.Groups | Where-Object Name -eq 'Azure DevOps project: Example project').Targets.Count | Should -Be 1
        ($plan.Groups | Where-Object Name -eq 'Azure DevOps repository: Example project/contoso-dataverse').Targets.Count | Should -Be 2
        ($plan.Groups | Where-Object Name -eq 'Azure DevOps repository: Example project/ALM4Dataverse').Targets.Count | Should -Be 1
        ($plan.Items | Where-Object Resource -eq 'Azure DevOps YAML pipeline').GroupIcon | Should -Be 'repo'
        ($plan.Items | Where-Object Resource -eq 'Azure DevOps pipeline repository permission').GroupName |
            Should -Be 'Azure DevOps repository: Example project/ALM4Dataverse'
    }

    It 'uses the reviewed required-action count in the Apply confirmation' {
        Mock Read-YesNo { $true }
        $confirmation = Confirm-SetupApplyPlan `
            -ProviderName 'GitHub Actions' `
            -TargetName 'owner/repo' `
            -ResourceChanges @(
                [pscustomobject]@{ Action = 'Create'; Resource = 'GitHub environment'; Target = 'owner/repo/PROD' }
                [pscustomobject]@{ Action = 'Optional'; Resource = 'Shared repository backup branch'; Target = 'owner/shared' }
                [pscustomobject]@{ Action = 'Already applied'; Resource = 'Entra app registration'; Target = 'example-app' }
                [pscustomobject]@{ Action = 'Review'; Resource = 'GitHub OIDC setting'; Target = 'owner/repo' }
            )

        $confirmation.Confirmed | Should -BeTrue
        $confirmation.ActionCount | Should -Be 1
        Should -Invoke Read-YesNo -Times 1 -Exactly -ParameterFilter {
            $Prompt -eq 'Apply these 1 reviewed action now?'
        }
    }

    It 'warns about unassessed Dataverse writes in the Apply confirmation' {
        Mock Read-YesNo {
            param($Prompt, $PromptGuidanceLines)
            $script:unassessedApplyPrompt = $Prompt
            $script:unassessedApplyGuidance = @($PromptGuidanceLines)
            $true
        }
        $confirmation = Confirm-SetupApplyPlan `
            -ProviderName 'GitHub Actions' `
            -TargetName 'owner/repo' `
            -ResourceChanges @(
                [pscustomobject]@{
                    Action   = 'Review'
                    Resource = 'Dataverse environment access'
                    Target   = 'E2E (https://e2e-unlisted.invalid)'
                    Details  = 'Could not inspect Dataverse users and roles.'
                }
            )

        $confirmation.Confirmed | Should -BeTrue
        $confirmation.ActionCount | Should -Be 0
        $confirmation.UnassessedDataverseAccessCount | Should -Be 1
        $script:unassessedApplyPrompt | Should -Be 'Apply these 0 reviewed actions and attempt the unassessed Dataverse writes now?'
        $guidance = $script:unassessedApplyGuidance -join "`n"
        $guidance | Should -Match 'Preview could not assess Dataverse user and role changes for 1 environment \(E2E \(https://e2e-unlisted\.invalid\)\)'
        $guidance | Should -Match 'not included in the reviewed action count'
    }

    It 'counts the pull-request action from the reviewed publication target' {
        Mock Read-YesNo { $true }
        $confirmation = Confirm-SetupApplyPlan `
            -ProviderName 'GitHub Actions' `
            -TargetName 'owner/repo' `
            -FileChanges @([pscustomobject]@{ Path = '.github/workflows/BUILD.yml'; Status = 'Modified' }) `
            -PublicationTarget ([pscustomobject]@{
                RepositoryName = 'owner/repo'
                RepositoryUrl = 'https://github.com/owner/repo'
                Mode = 'PullRequest'
                SourceBranch = 'setup/alm4dataverse-review'
                TargetBranch = 'main'
            })

        $confirmation.ActionCount | Should -Be 2
        Should -Invoke Read-YesNo -Times 1 -Exactly -ParameterFilter {
            $Prompt -eq 'Apply these 2 reviewed actions now?' -and
            $PromptGuidanceLines -notcontains 'Repository publication: Pull request from setup/alm4dataverse-review into main'
        }
    }

    It 'repeats preview values and rollback warnings in the Apply confirmation' {
        Mock Read-YesNo {
            param($Prompt, $PromptGuidanceLines)
            $script:setupApplyPrompt = $Prompt
            $script:setupApplyGuidance = @($PromptGuidanceLines)
            $true
        }
        $confirmation = Confirm-SetupApplyPlan `
            -ProviderName 'Azure DevOps' `
            -TargetName 'Example project/contoso-dataverse' `
            -TenantId 'example.invalid' `
            -EnvironmentConfigurations @([pscustomobject]@{
                ShortName = 'PROD'
                Url = 'https://contoso-production.crm.dynamics.com'
            }) `
            -ResourceChanges @(
                [pscustomobject]@{
                    Action = 'Update'
                    Resource = 'Azure DevOps variable group variable'
                    Target = 'Example project/Environment-PROD'
                    Details = 'Set runtime variable ''DATAVERSEENVVAR_contoso_apiurl'' to "https://api.contoso.example/v1".'
                }
                [pscustomobject]@{
                    Action = 'Update'
                    Resource = 'Azure DevOps variable group secret'
                    Target = 'Example project/Environment-PROD'
                    Details = 'Set runtime secret ''CONTOSO_API_KEY''; its value is hidden.'
                }
            )

        $confirmation.Confirmed | Should -BeTrue
        $confirmation.ActionCount | Should -Be 2
        $script:setupApplyPrompt | Should -Be 'Apply these 2 reviewed actions now?'
        ($script:setupApplyGuidance -join "`n") |
            Should -Match 'Entra tenant: example\.invalid'
        ($script:setupApplyGuidance -join "`n") |
            Should -Match 'Affected Dataverse environments: PROD \(https://contoso-production\.crm\.dynamics\.com\)'
        ($script:setupApplyGuidance -join "`n") |
            Should -Match 'DATAVERSEENVVAR_contoso_apiurl.*https://api\.contoso\.example/v1'
        ($script:setupApplyGuidance -join "`n") |
            Should -Match 'CONTOSO_API_KEY'
        $script:setupApplyGuidance |
            Should -Contain 'Setup can leave partial changes if it fails or is interrupted.'
        $script:setupApplyGuidance |
            Should -Contain 'You are responsible for being able to roll back any changes if needed; check your backups before proceeding.'
        $script:setupApplyGuidance |
            Should -Contain 'Secret values are intentionally omitted.'
    }

    It 'reports an unavailable preview before the review plan is initialized' {
        Set-StrictMode -Version Latest
        Remove-Variable -Name SetupReviewOutcomePlan -Scope Script -ErrorAction SilentlyContinue
        Remove-Variable -Name SetupReviewOutcomeFallback -Scope Script -ErrorAction SilentlyContinue

        $report = Get-SetupReviewOutcomeReport

        @($report.Items).Count | Should -Be 0
        $report.Message | Should -Match 'Preview was not completed'
    }

    It 'reports completed, not-run, and uncertain outcomes without hiding prior work' {
        $plan = Get-SetupReviewActionPlan -ResourceChanges @(
            [pscustomobject]@{ Action = 'Already applied'; Resource = 'Entra app registration'; Target = 'app'; Details = 'Created before preview.' }
            [pscustomobject]@{ Action = 'Create'; Resource = 'GitHub environment'; Target = 'owner/repo/PROD'; Details = 'Create the environment.' }
        )
        Set-SetupReviewOutcomePlan -ActionPlan $plan

        $report = Get-SetupReviewOutcomeReport
        $report.Items[0].Outcome | Should -Be 'Completed during setup'
        $report.Items[1].Outcome | Should -Be 'Not run'

        Set-SetupReviewOutcomeState -State 'Failed' -FailureMessage 'Repository publication failed.'
        $report = Get-SetupReviewOutcomeReport
        $report.Items[1].Outcome | Should -Be 'Outcome not confirmed'
        $report.Message | Should -Match 'may have completed'

        Set-SetupReviewOutcomeState -State 'Succeeded'
        $report = Get-SetupReviewOutcomeReport
        $report.Items[1].Outcome | Should -Be 'Completed'

        Set-SetupReviewOutcomePlan -ActionPlan $null
        Set-SetupReviewOutcomeFallback `
            -Steps @(
                [pscustomobject]@{ Name = 'Create application identity' }
                [pscustomobject]@{ Name = 'Choose publication method' }
            ) `
            -CompletedSteps ([bool[]]@($true, $false))
        $report = Get-SetupReviewOutcomeReport
        $report.Items[0].Outcome | Should -Be 'Completed step'
        $report.Items[1].Outcome | Should -Be 'Not run'
    }

    It 'summarizes each file action separately from its destination' {
        $plan = Get-SetupReviewActionPlan -FileChanges @(
            [pscustomobject]@{ Path = 'added.yml'; Status = 'Added' }
            [pscustomobject]@{ Path = 'updated.yml'; Status = 'Modified' }
            [pscustomobject]@{ Path = 'removed.yml'; Status = 'Deleted' }
        ) -PublicationTarget ([pscustomobject]@{
            RepositoryName = 'owner/repo'
            RepositoryUrl = 'https://github.com/owner/repo'
            TargetBranch = 'main'
        })

        ($plan.Items | Where-Object { $_.Action -eq 'Add' }).Type | Should -Be 'File'
        ($plan.Items | Where-Object { $_.Action -eq 'Add' }).Icon | Should -Be 'file'
        ($plan.Items | Where-Object { $_.Action -eq 'Add' }).DisplayName | Should -Be 'File added.yml'
        ($plan.Items | Where-Object { $_.Action -eq 'Add' }).ParentName | Should -Be 'Branch: main (commit to branch)'
        ($plan.Items | Where-Object { $_.Action -eq 'Add' }).Details | Should -Match 'Repository: owner/repo\s+Branch: main'
        ($plan.Items | Where-Object { $_.Action -eq 'Add' }).Summary |
            Should -Be "Commit this new file to branch 'main'. Select to inspect the exact diff."
        ($plan.Items | Where-Object { $_.Action -eq 'Add' }).GroupName | Should -Be 'GitHub repository: owner/repo'
        ($plan.Items | Where-Object { $_.Action -eq 'Update' }).Summary |
            Should -Be "Commit this file update to branch 'main'. Select to inspect the exact diff."
        ($plan.Items | Where-Object { $_.Action -eq 'Delete' }).Summary |
            Should -Be "Commit this file deletion to branch 'main'. Select to inspect the exact diff."
    }

    It 'places pull-request publication under the same source-branch parent as file changes' {
        $plan = Get-SetupReviewActionPlan `
            -FileChanges @([pscustomobject]@{ Path = '.github/workflows/BUILD.yml'; Status = 'Modified' }) `
            -PublicationTarget ([pscustomobject]@{
                RepositoryName = 'owner/repo'
                RepositoryUrl = 'https://github.com/owner/repo'
                Mode = 'PullRequest'
                SourceBranch = 'setup/alm4dataverse-review'
                TargetBranch = 'main'
                PullRequestTitle = 'Add ALM4Dataverse workflows'
            })

        $fileAction = @($plan.Items | Where-Object Kind -eq 'File')[0]
        $pullRequestAction = @($plan.Items | Where-Object Kind -eq 'Publication')[0]
        $fileAction.ParentName | Should -Be 'Branch: setup/alm4dataverse-review (commit to branch)'
        $pullRequestAction.ParentName | Should -Be $fileAction.ParentName
        $pullRequestAction.OperationName | Should -Be 'Open or update pull request'
        $pullRequestAction.Summary | Should -Be "Open or update a pull request from 'setup/alm4dataverse-review' into 'main'."
        $pullRequestAction.Details | Should -Match 'Add ALM4Dataverse workflows'
        $plan.Groups.Count | Should -Be 1
        $plan.Groups[0].Targets.Count | Should -Be 1
        $plan.Groups[0].Targets[0].Items.Count | Should -Be 2
    }

    It 'nests Dataverse role grants under the matching application and service-account users' {
        $plan = Get-SetupReviewActionPlan -ResourceChanges @(
            [pscustomobject]@{
                Action = 'Create'
                Resource = 'Dataverse application user'
                Target = 'PROD (https://contoso-production.crm.dynamics.com)'
                Details = "Create the application user for Entra application 'example-app-id' in tenant 'example.invalid'."
            }
            [pscustomobject]@{
                Action = 'Grant'
                Resource = 'Dataverse System Administrator role'
                Target = 'Application user / PROD (https://contoso-production.crm.dynamics.com)'
                Details = "Grant the System Administrator role to the existing application user 'example-app-id'."
            }
            [pscustomobject]@{
                Action = 'Grant'
                Resource = 'Dataverse System Customizer role'
                Target = 'Application user / PROD (https://contoso-production.crm.dynamics.com)'
                Details = "Grant the System Customizer role to the existing application user 'example-app-id'."
            }
            [pscustomobject]@{
                Action = 'Create'
                Resource = 'Dataverse service-account user'
                Target = 'automation@example.invalid / PROD (https://contoso-production.crm.dynamics.com)'
                Details = "Create the licensed service-account user 'automation@example.invalid'."
            }
            [pscustomobject]@{
                Action = 'Grant'
                Resource = 'Dataverse System Administrator role'
                Target = 'automation@example.invalid / PROD (https://contoso-production.crm.dynamics.com)'
                Details = "Grant the System Administrator role to the existing service-account user 'automation@example.invalid'."
            }
        )

        $applicationUser = @($plan.Items | Where-Object Resource -eq 'Dataverse application user')[0]
        $applicationRole = @($plan.Items | Where-Object { $_.Resource -eq 'Dataverse System Administrator role' -and $_.Details -like '*existing application user*' })[0]
        $customizerRole = @($plan.Items | Where-Object Resource -eq 'Dataverse System Customizer role')[0]
        $serviceAccount = @($plan.Items | Where-Object Resource -eq 'Dataverse service-account user')[0]
        $serviceAccountRole = @($plan.Items | Where-Object { $_.Details -like '*existing service-account user*' })[0]
        $applicationRole.ParentName | Should -Be $applicationUser.ParentName
        $serviceAccountRole.ParentName | Should -Be $serviceAccount.ParentName
        $applicationUser.GroupName | Should -Be $applicationRole.GroupName
        $serviceAccount.GroupName | Should -Be $serviceAccountRole.GroupName
        $applicationRole.OperationName | Should -Be 'Grant System Administrator role'
        $customizerRole.ParentName | Should -Be $applicationUser.ParentName
        $customizerRole.Icon | Should -Be 'shield'
        $customizerRole.OperationName | Should -Be 'Grant System Customizer role'
        $serviceAccountRole.OperationName | Should -Be 'Grant System Administrator role'
    }

    It 'shows completion outcomes under the same context and target hierarchy as preview' {
        $script:setupOutcomeHostMessages = [System.Collections.Generic.List[string]]::new()
        Mock Write-Host { $script:setupOutcomeHostMessages.Add([string]$Object) }
        $outcomes = @(
            [pscustomobject]@{
                GroupName = 'GitHub repository: owner/repo'
                ParentName = 'GitHub environment PROD'
                Target = 'owner/repo/PROD'
                OperationName = 'Create GitHub environment'
                Label = 'Create environment'
                Outcome = 'Completed'
                Summary = 'Create the production environment.'
                Details = 'Set the requested approval policy.'
                Links = @([pscustomobject]@{ Label = 'Environment'; Url = 'https://github.com/owner/repo/settings/environments/PROD' })
            }
            [pscustomobject]@{
                GroupName = 'GitHub repository: owner/repo'
                ParentName = 'GitHub environment PROD'
                Target = 'owner/repo/PROD'
                OperationName = 'Create environment secret'
                Label = 'Create secret'
                Outcome = 'Completed during setup'
                Summary = ''
                Details = ''
                Links = @()
            }
            [pscustomobject]@{
                GroupName = 'GitHub repository: owner/repo'
                ParentName = 'Branch: main (commit to branch)'
                Target = 'owner/repo/main'
                OperationName = 'Commit workflow file'
                Label = 'Commit file'
                Outcome = 'Review only'
                Summary = ''
                Details = ''
                Links = @()
            }
            [pscustomobject]@{
                GroupName = 'Azure DevOps project: Example'
                ParentName = 'Azure DevOps variable group PROD'
                Target = 'Example/PROD'
                OperationName = 'Update variable group'
                Label = 'Update variables'
                Outcome = 'Not run'
                Summary = ''
                Details = ''
                Links = @()
            }
            [pscustomobject]@{
                GroupName = 'Azure DevOps project: Example'
                ParentName = 'Azure DevOps service connection PROD'
                Target = 'Example/PROD'
                OperationName = 'Grant service-connection access'
                Label = 'Grant access'
                Outcome = 'Outcome not confirmed'
                Summary = ''
                Details = ''
                Links = @()
            }
            [pscustomobject]@{
                GroupName = 'Azure DevOps project: Example'
                ParentName = 'Azure DevOps repository: Example/repo'
                Target = 'Example/repo'
                OperationName = 'Create backup branch'
                Label = 'Create backup'
                Outcome = 'Optional; verify selection'
                Summary = ''
                Details = ''
                Links = @()
            }
        )

        Show-SetupActionOutcomeSummary -ActionOutcomes $outcomes -OutcomeMessage 'Setup stopped; verify partial changes.'

        $rendered = $script:setupOutcomeHostMessages -join "`n"
        $rendered | Should -Match 'Setup stopped; verify partial changes.'
        $script:setupOutcomeHostMessages | Should -Contain 'GitHub repository: owner/repo'
        $script:setupOutcomeHostMessages | Should -Contain '  GitHub environment PROD'
        $script:setupOutcomeHostMessages | Should -Contain '    Completed: Create GitHub environment'
        $script:setupOutcomeHostMessages | Should -Contain '    Completed during setup: Create environment secret'
        $script:setupOutcomeHostMessages | Should -Contain '    Review only: Commit workflow file'
        $script:setupOutcomeHostMessages | Should -Contain 'Azure DevOps project: Example'
        $script:setupOutcomeHostMessages | Should -Contain '  Azure DevOps variable group PROD'
        $script:setupOutcomeHostMessages | Should -Contain '    Not run: Update variable group'
        $script:setupOutcomeHostMessages | Should -Contain '    Outcome not confirmed: Grant service-connection access'
        $script:setupOutcomeHostMessages | Should -Contain '    Optional; verify selection: Create backup branch'
        $rendered | Should -Match 'Set the requested approval policy.'
        $rendered | Should -Match 'Environment: https://github.com/owner/repo/settings/environments/PROD'
    }

    It 'formats captured setup output by stream type and escapes markup' {
        ConvertTo-SetupActivityOutputLine -Entry $null | Should -BeNullOrEmpty
        ConvertTo-SetupActivityOutputLine -Entry '   ' | Should -BeNullOrEmpty
        ConvertTo-SetupActivityOutputLine -Entry 42 | Should -Be '[white]42[/]'
        ConvertTo-SetupActivityOutputLine -Entry ([System.Management.Automation.InformationRecord]::new('[info]', 'test')) |
            Should -Be '[grey][[info]][/]'
        ConvertTo-SetupActivityOutputLine -Entry ([System.Management.Automation.WarningRecord]::new('warning')) |
            Should -Be '[yellow]warning[/]'
        ConvertTo-SetupActivityOutputLine -Entry ([System.Management.Automation.VerboseRecord]::new('verbose')) |
            Should -Be '[deepskyblue1]verbose[/]'
        ConvertTo-SetupActivityOutputLine -Entry ([System.Management.Automation.DebugRecord]::new('debug')) |
            Should -Be '[mediumpurple3]debug[/]'
        ConvertTo-SetupActivityOutputLine -Entry ([System.Management.Automation.ErrorRecord]::new(
                [System.Exception]::new('error'),
                'test',
                [System.Management.Automation.ErrorCategory]::NotSpecified,
                $null
            )) | Should -Be '[red3_1]error[/]'
    }

    It 'shows the recent activity output and an empty-output placeholder' {
        [Spectre.Console.AnsiConsole]::Output.Clear()
        Show-SetupActivityOutputPanel -Heading 'Build output' -Lines @('first', 'second', 'third') -MaxLines 2
        $renderedPanel = [Spectre.Console.AnsiConsole]::Output[0].ToString()
        $renderedPanel | Should -Match '\.\.\. 1 earlier line\(s\) omitted \.\.\.'
        $renderedPanel | Should -Not -Match 'first'
        $renderedPanel | Should -Match 'second'
        $renderedPanel | Should -Match 'third'

        [Spectre.Console.AnsiConsole]::Output.Clear()
        Show-SetupActivityOutputPanel -Heading 'No output' -Lines @()
        [Spectre.Console.AnsiConsole]::Output[0].ToString() |
            Should -Match 'No additional output was produced for this action.'
    }

    It 'classifies added, modified, and deleted files across the requested roots' {
        $repositoryRoot = Join-Path $TestDrive 'repository'
        $previewRoot = Join-Path $TestDrive 'preview'
        foreach ($root in @($repositoryRoot, $previewRoot)) {
            New-Item -ItemType Directory -Path (Join-Path $root '.github/workflows') -Force | Out-Null
            New-Item -ItemType Directory -Path (Join-Path $root 'pipelines') -Force | Out-Null
        }

        [System.IO.File]::WriteAllText((Join-Path $repositoryRoot '.github/workflows/BUILD.yml'), "old build`n")
        [System.IO.File]::WriteAllText((Join-Path $previewRoot '.github/workflows/BUILD.yml'), "new build`n")
        [System.IO.File]::WriteAllText((Join-Path $repositoryRoot '.github/workflows/unchanged.yml'), "same`n")
        [System.IO.File]::WriteAllText((Join-Path $previewRoot '.github/workflows/unchanged.yml'), "same`n")
        [System.IO.File]::WriteAllText((Join-Path $repositoryRoot 'pipelines/DEPLOY-main.yml'), "removed`n")
        [System.IO.File]::WriteAllText((Join-Path $previewRoot 'pipelines/EXPORT.yml'), "added`n")
        [System.IO.File]::WriteAllText((Join-Path $repositoryRoot 'alm-config.psd1'), "old config`n")
        [System.IO.File]::WriteAllText((Join-Path $previewRoot 'alm-config.psd1'), "new config`n")
        [System.IO.File]::WriteAllText((Join-Path $repositoryRoot 'outside-scope.txt'), "original`n")
        [System.IO.File]::WriteAllText((Join-Path $previewRoot 'outside-scope.txt'), "ignored`n")

        $changes = @(Get-SetupRepositoryFileChange `
                -RepositoryRoot $repositoryRoot `
                -PreviewRoot $previewRoot `
                -RelativePaths @('.github', 'pipelines', 'alm-config.psd1'))

        $changes.Count | Should -Be 4
        ($changes | Where-Object Path -eq '.github/workflows/BUILD.yml').Status | Should -Be Modified
        ($changes | Where-Object Path -eq 'alm-config.psd1').Status | Should -Be Modified
        ($changes | Where-Object Path -eq 'pipelines/DEPLOY-main.yml').Status | Should -Be Deleted
        ($changes | Where-Object Path -eq 'pipelines/EXPORT.yml').Status | Should -Be Added
        $changes.Path | Should -Not -Contain 'outside-scope.txt'
        $changes.Path | Should -Not -Contain '.github/workflows/unchanged.yml'
    }

    It 'ignores line-ending-only differences when planning file changes' {
        $repositoryRoot = Join-Path $TestDrive 'line-ending/repository'
        $previewRoot = Join-Path $TestDrive 'line-ending/preview'
        foreach ($root in @($repositoryRoot, $previewRoot)) {
            New-Item -ItemType Directory -Path (Join-Path $root '.github/workflows') -Force | Out-Null
        }

        [System.IO.File]::WriteAllText((Join-Path $repositoryRoot '.github/workflows/BUILD.yml'), "name: BUILD`r`n`r`non: push`r`n")
        [System.IO.File]::WriteAllText((Join-Path $previewRoot '.github/workflows/BUILD.yml'), "name: BUILD`n`non: push`n")

        $changes = @(Get-SetupRepositoryFileChange `
                -RepositoryRoot $repositoryRoot `
                -PreviewRoot $previewRoot `
                -RelativePaths @('.github'))

        $changes.Count | Should -Be 0
    }

    It 'writes generated text only when content meaning changes' {
        $path = Join-Path $TestDrive 'generated-workflow.yml'
        [System.IO.File]::WriteAllText($path, "name: BUILD`r`non: push`r`n")
        $originalContent = [System.IO.File]::ReadAllText($path)

        Set-SetupGeneratedTextFile -Path $path -Content "name: BUILD`non: push`n" | Should -BeFalse
        [System.IO.File]::ReadAllText($path) | Should -BeExactly $originalContent

        Set-SetupGeneratedTextFile -Path $path -Content "name: CHANGED`non: push`n" | Should -BeTrue
        [System.IO.File]::ReadAllText($path) | Should -Match 'name: CHANGED'
    }

    It 'ignores alm-config.psd1 changes that only reorder or requote the same data' {
        $repositoryRoot = Join-Path $TestDrive 'config-order/repository'
        $previewRoot = Join-Path $TestDrive 'config-order/preview'
        foreach ($root in @($repositoryRoot, $previewRoot)) {
            New-Item -ItemType Directory -Path $root -Force | Out-Null
        }

        [System.IO.File]::WriteAllText((Join-Path $repositoryRoot 'alm-config.psd1'), @'
@{
    # Application-owned comment.
    solutionCheck = @{
        enabled = $true
        failThreshold = 'High'
    }
    d365Apps = @(
        @{ uniqueName = 'msdyn_SalesApp'; minimumVersion = '1.0.0.0' }
    )
}
'@)
        [System.IO.File]::WriteAllText((Join-Path $previewRoot 'alm-config.psd1'), @'
@{
    d365Apps = @(
        @{
            'minimumVersion' = '1.0.0.0'
            'uniqueName' = 'msdyn_SalesApp'
        }
    )
    solutionCheck = @{
        'failThreshold' = 'High'
        'enabled' = $true
    }
}
'@)

        $changes = @(Get-SetupRepositoryFileChange `
                -RepositoryRoot $repositoryRoot `
                -PreviewRoot $previewRoot `
                -RelativePaths @('alm-config.psd1'))
        $changes.Count | Should -Be 0

        [System.IO.File]::WriteAllText((Join-Path $previewRoot 'alm-config.psd1'), @'
@{
    solutionCheck = @{
        enabled = $false
        failThreshold = 'High'
    }
    d365Apps = @(
        @{ uniqueName = 'msdyn_SalesApp'; minimumVersion = '1.0.0.0' }
    )
}
'@)
        $changes = @(Get-SetupRepositoryFileChange `
                -RepositoryRoot $repositoryRoot `
                -PreviewRoot $previewRoot `
                -RelativePaths @('alm-config.psd1'))
        $changes.Count | Should -Be 1
        $changes[0].Status | Should -Be Modified
    }

    It 'aligns shared context and pairs changed lines for a side-by-side diff' {
        $rows = @(Get-SetupSideBySideDiffRow `
                -BeforeContent "first`nold line`nlast" `
                -AfterContent "first`nnew line`nextra line`nlast")

        $rows.Count | Should -Be 4
        $rows[0].Type | Should -Be Context
        $rows[0].LeftText | Should -Be first
        $rows[1].Type | Should -Be Modified
        $rows[1].LeftText | Should -Be 'old line'
        $rows[1].RightText | Should -Be 'new line'
        $rows[2].Type | Should -Be Added
        $rows[2].RightText | Should -Be 'extra line'
        $rows[3].Type | Should -Be Context
        $rows[3].LeftText | Should -Be last
    }

    It 'wraps text to the requested column width and clamps viewer scrolling' {
        Get-SetupDiffTextSegment -Text 'abcdefghij' -Width 4 | Should -Be @('abcd', 'efgh', 'ij')
        Get-SetupDiffNextStartIndex -CurrentStartIndex 8 -PageSize 5 -RowCount 20 -Key PageDown | Should -Be 13
        Get-SetupDiffNextStartIndex -CurrentStartIndex 8 -PageSize 5 -RowCount 20 -Key PageUp | Should -Be 3
        Get-SetupDiffNextStartIndex -CurrentStartIndex 8 -PageSize 5 -RowCount 20 -Key End | Should -Be 15
        Get-SetupDiffNextStartIndex -CurrentStartIndex 8 -PageSize 5 -RowCount 20 -Key DownArrow | Should -Be 9
        Get-SetupDiffNextStartIndex -CurrentStartIndex 0 -PageSize 5 -RowCount 20 -Key UpArrow | Should -Be 0
    }

    It 'renders deleted and added lines with distinct colors' {
        Show-SetupSideBySideDiff -Title 'Repository file changes' -FileChanges @([pscustomobject]@{
                Path          = 'pipelines/BUILD.yml'
                Status        = 'Modified'
                BeforeContent = "old line`n"
                AfterContent  = "new line`n"
            }) -NoPaging

        $renderedOutput = [Spectre.Console.AnsiConsole]::Output -join "`n"
        $renderedOutput | Should -Match '\[red3_1\]'
        $renderedOutput | Should -Match '\[green3_1\]'
        $renderedOutput | Should -Match '\[bold dodgerblue1\]BEFORE\[/\]'
        $renderedOutput | Should -Match '\[bold gold1\]AFTER\[/\]'
        $renderedOutput | Should -Match 'ALM4Dataverse Setup - Repository file changes'
        $renderedOutput.IndexOf('[yellow]Modified: pipelines/BUILD.yml[/]') |
            Should -BeLessThan $renderedOutput.IndexOf('[bold dodgerblue1]BEFORE[/]')
        ([regex]::Matches($renderedOutput, [regex]::Escape('Modified: pipelines/BUILD.yml'))).Count |
            Should -Be 1
    }

    It 'rejects attempts to render multiple files in a single diff view' {
        $changes = @(
            [pscustomobject]@{ Path = 'one.txt'; Status = 'Modified'; BeforeContent = 'old'; AfterContent = 'new' }
            [pscustomobject]@{ Path = 'two.txt'; Status = 'Added'; BeforeContent = $null; AfterContent = 'new' }
        )

        { Show-SetupSideBySideDiff -FileChanges $changes } | Should -Throw '*one file at a time*'
    }

    It 'lists config with other changed files and separates the done action' {
        Mock Show-SetupSideBySideDiff {}
        $script:reviewedActionItems = @()
        $script:lastReviewDetailMenuItems = @()
        $script:lastReviewDetailActionItems = @()
        $script:lastReviewDetailPreservesContent = $false
        Mock Show-SetupReviewActionDetails {
            $script:reviewedActionItems += $ActionItem
        }
        $changes = @(
            [pscustomobject]@{ Path = 'alm-config.psd1'; Status = 'Modified'; BeforeContent = 'old'; AfterContent = 'new' }
            [pscustomobject]@{ Path = 'pipelines/BUILD.yml'; Status = 'Added'; BeforeContent = $null; AfterContent = 'pipeline' }
        )
        $resourceChanges = @([pscustomobject]@{
                Action = 'Ensure'
                Resource = 'GitHub environment'
                Target = 'owner/repo/PROD'
                Details = 'Set variables and approvals; secret values are hidden.'
            })
        $script:reviewSelections = [System.Collections.Generic.Queue[int]]::new()
        $script:reviewSelections.Enqueue(0)
        $script:reviewSelections.Enqueue(1)
        $script:reviewSelections.Enqueue(3)
        Mock Select-FromMenu {
            if ($Title -eq 'Action details') {
                $script:lastReviewDetailMenuItems = @($Items)
                $script:lastReviewDetailActionItems = @($ActionItems)
                $script:lastReviewDetailPreservesContent = $PreserveExistingContent
                return 0
            }
            $script:lastReviewMenuItems = @($Items)
            $script:lastReviewActionItems = @($ActionItems)
            $script:lastReviewActionSectionTitle = $ActionSectionTitle
            $script:reviewSelections.Dequeue()
        }

        Show-SetupChangeReview `
            -FileChanges $changes `
            -ResourceChanges $resourceChanges `
            -ResourceChangeNote 'Prerequisite resources are excluded.' `
            -SummaryAction {}

        @($script:lastReviewMenuItems | Where-Object { $_ -like '*Update alm-config.psd1*' }).Count |
            Should -Be 1
        @($script:lastReviewMenuItems | Where-Object { $_ -like '*Add pipelines/BUILD.yml*' }).Count |
            Should -Be 1
        $script:lastReviewMenuItems[-1] | Should -Be 'Done reviewing'
        $script:lastReviewActionItems | Should -Be @('Done reviewing')
        $script:lastReviewActionSectionTitle | Should -Be '---'
        $script:lastReviewDetailMenuItems | Should -Be @('Back to setup changes')
        $script:lastReviewDetailActionItems | Should -Be @('Back to setup changes')
        $script:lastReviewDetailPreservesContent | Should -BeTrue
        ($script:reviewedActionItems | Where-Object Kind -eq 'Resource').Resource |
            Should -Be 'GitHub environment'
        Should -Invoke Show-SetupSideBySideDiff -Times 1 -Exactly -ParameterFilter {
            $Title -eq 'Repository file changes' -and
            $FileChanges.Count -eq 1 -and
            $FileChanges[0].Path -eq 'alm-config.psd1'
        }

        $script:previewSummaryCalls = 0
        $script:reviewSelections.Enqueue(1)
        $script:reviewSelections.Enqueue(2)
        Show-SetupChangeReview -FileChanges $changes -SummaryAction { $script:previewSummaryCalls++ } -PreviewOnly
        $script:previewSummaryCalls | Should -Be 2
        Should -Invoke Show-SetupSideBySideDiff -Times 1 -Exactly -ParameterFilter {
            $Title -eq 'Repository file changes' -and
            $FileChanges.Count -eq 1 -and
            $FileChanges[0].Path -eq 'pipelines/BUILD.yml' -and
            $NoPaging
        }
    }

    It 'runs the summary action in caller scope so setup helpers remain available' {
        Mock Write-Section {
            $script:summaryReviewHeading = $Message
        }
        Mock Show-SetupResourceChangeSummary {}
        Mock Show-SetupFileChangeSummary {}
        Mock Select-FromMenu { 0 }

        & {
            $reviewHeading = 'Review setup changes'
            $summaryAction = {
                Write-Section -Message $reviewHeading
            }
            Show-SetupChangeReview -SummaryAction $summaryAction
        }

        $script:summaryReviewHeading | Should -Be 'Review setup changes'
        Should -Invoke Write-Section -Times 1 -Exactly
    }
}

Describe 'Dataverse principal change planning' {
    BeforeEach {
        Mock Get-SetupAccessTokenCallback {
            [scriptblock]::Create('param($ResourceUrl) "test-token"')
        }
    }

    It 'detects changes to the Dataverse application or service-account identity' {
        $existing = [pscustomobject]@{
            Credentials = [pscustomobject]@{ ApplicationId = 'app-id' }
            ServiceAccountUPN = 'automation@example.com'
        }

        Test-SetupDataversePrincipalsChanged -Configuration $null -ExistingConfiguration $existing | Should -BeFalse
        Test-SetupDataversePrincipalsChanged -Configuration $existing -ExistingConfiguration $null | Should -BeTrue

        $sameIdentity = [pscustomobject]@{
            Credentials = [pscustomobject]@{ ApplicationId = 'APP-ID' }
            ServiceAccountUPN = 'AUTOMATION@example.com'
        }
        Test-SetupDataversePrincipalsChanged -Configuration $sameIdentity -ExistingConfiguration $existing | Should -BeFalse

        $changedApplication = [pscustomobject]@{
            Credentials = [pscustomobject]@{ ApplicationId = 'different-app-id' }
            ServiceAccountUPN = 'automation@example.com'
        }
        Test-SetupDataversePrincipalsChanged -Configuration $changedApplication -ExistingConfiguration $existing | Should -BeTrue

        $existingWithBusinessUnit = [pscustomobject]@{
            Credentials = [pscustomobject]@{ ApplicationId = 'app-id' }
            ServiceAccountUPN = 'automation@example.com'
            ServiceAccountBusinessUnit = 'Contoso'
        }
        Test-SetupDataversePrincipalsChanged -Configuration $existingWithBusinessUnit -ExistingConfiguration $existing | Should -BeTrue

        $changedServiceAccount = [pscustomobject]@{
            Credentials = [pscustomobject]@{ ApplicationId = 'app-id' }
            ServiceAccountUPN = 'different@example.com'
        }
        Test-SetupDataversePrincipalsChanged -Configuration $changedServiceAccount -ExistingConfiguration $existing | Should -BeTrue

        $sameBusinessUnit = [pscustomobject]@{
            Credentials = [pscustomobject]@{ ApplicationId = 'app-id' }
            ServiceAccountUPN = 'automation@example.com'
            ServiceAccountBusinessUnit = ' contoso '
        }
        Test-SetupDataversePrincipalsChanged -Configuration $sameBusinessUnit -ExistingConfiguration $existingWithBusinessUnit | Should -BeFalse
    }

    It 'plans missing application and service-account users and their role grants' {
        Mock Get-DataverseConnection { [pscustomobject]@{ Url = $Url } }
        Mock Get-DataverseRecord {
            switch ($TableName) {
                'businessunit' { [pscustomobject]@{ businessunitid = 'root-business-unit' } }
                'role' {
                    if ($FilterValues.name -eq 'System Customizer') {
                        [pscustomobject]@{ roleid = 'system-customizer-role' }
                    }
                    else {
                        [pscustomobject]@{ roleid = 'system-administrator-role' }
                    }
                }
                'systemuser' {
                    if ($FilterValues.ContainsKey('applicationid')) {
                        return $null
                    }
                    [pscustomobject]@{ systemuserid = 'service-account-user'; businessunitid = [pscustomobject]@{ TableName = 'businessunit'; Id = 'root-business-unit' } }
                }
                'systemuserroles' { return $null }
            }
        }

        $changes = @(Get-SetupDataversePrincipalChanges `
                -EnvironmentUrl 'https://prod.example.com' `
                -EnvironmentName PROD `
                -ApplicationId app-id `
                -ServiceAccountUPN automation@example.com `
                -TenantId example.com)

        $changes.Count | Should -Be 4
        $changes[0].Resource | Should -Be 'Dataverse application user'
        $changes[0].Action | Should -Be Create
        $changes[0].Details | Should -Match "application user 'app-id' in the root business unit"
        $changes[1].Resource | Should -Be 'Dataverse System Administrator role'
        $changes[1].Details | Should -Match "new application user 'app-id'"
        $changes[2].Resource | Should -Be 'Dataverse System Customizer role'
        $changes[2].Details | Should -Match "new application user 'app-id'"
        $changes[3].Resource | Should -Be 'Dataverse System Administrator role'
        $changes[3].Details | Should -Match "existing service-account user 'automation@example.com'"
    }

    It 'plans a missing System Customizer role for an existing application user' {
        Mock Get-DataverseConnection { [pscustomobject]@{ Url = $Url } }
        Mock Get-DataverseRecord {
            switch ($TableName) {
                'businessunit' { [pscustomobject]@{ businessunitid = 'root-business-unit' } }
                'role' {
                    if ($FilterValues.name -eq 'System Customizer') {
                        [pscustomobject]@{ roleid = 'system-customizer-role' }
                    }
                    else {
                        [pscustomobject]@{ roleid = 'system-administrator-role' }
                    }
                }
                'systemuser' {
                    if ($FilterValues.ContainsKey('applicationid')) {
                        [pscustomobject]@{ systemuserid = 'application-user'; businessunitid = 'root-business-unit' }
                    }
                    else {
                        [pscustomobject]@{ systemuserid = 'service-account-user'; businessunitid = [pscustomobject]@{ TableName = 'businessunit'; Id = 'root-business-unit' } }
                    }
                }
                'systemuserroles' {
                    if ($FilterValues.roleid -eq 'system-customizer-role') {
                        return $null
                    }
                    [pscustomobject]@{ systemuserid = $FilterValues.systemuserid }
                }
            }
        }

        $changes = @(Get-SetupDataversePrincipalChanges `
                -EnvironmentUrl 'https://prod.example.com' `
                -EnvironmentName PROD `
                -ApplicationId app-id `
                -ServiceAccountUPN automation@example.com `
                -TenantId example.com)

        $changes.Count | Should -Be 1
        $changes[0].Action | Should -Be Grant
        $changes[0].Resource | Should -Be 'Dataverse System Customizer role'
        $changes[0].Details | Should -Match "root-business-unit System Customizer role.*existing application user 'app-id'"
    }

    It 'plans no changes when both users already have the role' {
        Mock Get-DataverseConnection { [pscustomobject]@{ Url = $Url } }
        Mock Get-DataverseRecord {
            switch ($TableName) {
                'businessunit' { [pscustomobject]@{ businessunitid = 'root-business-unit' } }
                'role' {
                    if ($FilterValues.name -eq 'System Customizer') {
                        [pscustomobject]@{ roleid = 'system-customizer-role' }
                    }
                    else {
                        [pscustomobject]@{ roleid = 'system-administrator-role' }
                    }
                }
                'systemuser' {
                    if ($FilterValues.ContainsKey('applicationid')) {
                        [pscustomobject]@{ systemuserid = 'application-user'; businessunitid = 'root-business-unit' }
                    }
                    else {
                        [pscustomobject]@{ systemuserid = 'service-account-user'; businessunitid = [pscustomobject]@{ TableName = 'businessunit'; Id = 'root-business-unit' } }
                    }
                }
                'systemuserroles' { [pscustomobject]@{ systemuserid = $FilterValues.systemuserid } }
            }
        }

        $changes = @(Get-SetupDataversePrincipalChanges `
                -EnvironmentUrl 'https://prod.example.com' `
                -EnvironmentName PROD `
                -ApplicationId app-id `
                -ServiceAccountUPN automation@example.com `
                -TenantId example.com)

        $changes | Should -BeNullOrEmpty
    }

    It 'fails closed when the Dataverse connection cannot be established' {
        Mock Get-DataverseConnection { $null }

        {
            Get-SetupDataversePrincipalChanges `
                -EnvironmentUrl 'https://prod.example.com' `
                -EnvironmentName PROD `
                -ApplicationId app-id `
                -ServiceAccountUPN automation@example.com `
                -TenantId example.com
        } | Should -Throw '*the review cannot determine the changes*'
    }

    It 'fails closed when the root business unit is missing' {
        Mock Get-DataverseConnection { [pscustomobject]@{ Url = $Url } }
        Mock Get-DataverseRecord { $null }

        {
            Get-SetupDataversePrincipalChanges `
                -EnvironmentUrl 'https://prod.example.com' `
                -EnvironmentName PROD `
                -ApplicationId app-id `
                -ServiceAccountUPN automation@example.com `
                -TenantId example.com
        } | Should -Throw '*root business unit was not found*'
    }

    It 'fails closed when the System Administrator role is missing' {
        Mock Get-DataverseConnection { [pscustomobject]@{ Url = $Url } }
        Mock Get-DataverseRecord {
            if ($TableName -eq 'businessunit') {
                [pscustomobject]@{ businessunitid = 'root-business-unit' }
            }
        }

        {
            Get-SetupDataversePrincipalChanges `
                -EnvironmentUrl 'https://prod.example.com' `
                -EnvironmentName PROD `
                -ApplicationId app-id `
                -ServiceAccountUPN automation@example.com `
                -TenantId example.com
        } | Should -Throw '*System Administrator role was not found*'
    }

    It 'fails closed when the System Customizer role is missing' {
        Mock Get-DataverseConnection { [pscustomobject]@{ Url = $Url } }
        Mock Get-DataverseRecord {
            switch ($TableName) {
                'businessunit' { [pscustomobject]@{ businessunitid = 'root-business-unit' } }
                'role' {
                    if ($FilterValues.name -eq 'System Administrator') {
                        [pscustomobject]@{ roleid = 'root-admin-role' }
                    }
                }
            }
        }

        {
            Get-SetupDataversePrincipalChanges `
                -EnvironmentUrl 'https://prod.example.com' `
                -EnvironmentName PROD `
                -ApplicationId app-id `
                -ServiceAccountUPN automation@example.com `
                -TenantId example.com
        } | Should -Throw '*System Customizer role was not found*'
    }

    It 'plans named business unit creation, movement, and role lookup for the service account' {
        Mock Get-DataverseConnection { [pscustomobject]@{ Url = $Url } }
        $script:serviceAccountInNamedBusinessUnit = $true
        $script:principalQueries = [System.Collections.Generic.List[object]]::new()
        Mock Get-DataverseRecord {
            $script:principalQueries.Add([pscustomobject]@{ Table = $TableName; Filter = $FilterValues })
            switch ($TableName) {
                'businessunit' {
                    if ($FilterValues.ContainsKey('name') -and $FilterValues.name -eq 'Contoso') {
                        [pscustomobject]@{ businessunitid = 'contoso-business-unit'; name = 'Contoso' }
                    }
                    else {
                        [pscustomobject]@{ businessunitid = 'root-business-unit'; name = 'Root' }
                    }
                }
                'role' {
                    if ($FilterValues.businessunitid -eq 'contoso-business-unit') {
                        [pscustomobject]@{ roleid = 'contoso-admin-role' }
                    }
                    elseif ($FilterValues.name -eq 'System Customizer') {
                        [pscustomobject]@{ roleid = 'root-customizer-role' }
                    }
                    else {
                        [pscustomobject]@{ roleid = 'root-admin-role' }
                    }
                }
                'systemuser' {
                    if ($FilterValues.ContainsKey('applicationid')) {
                        [pscustomobject]@{ systemuserid = 'application-user'; businessunitid = 'root-business-unit' }
                    }
                    elseif ($script:serviceAccountInNamedBusinessUnit) {
                        [pscustomobject]@{ systemuserid = 'service-account-user'; businessunitid = [pscustomobject]@{ TableName = 'businessunit'; Id = 'root-business-unit' } }
                    }
                }
                'systemuserroles' {
                    if (
                        ($FilterValues.systemuserid -eq 'service-account-user' -and $FilterValues.roleid -eq 'contoso-admin-role') -or
                        ($FilterValues.systemuserid -eq 'application-user' -and $FilterValues.roleid -in @('root-admin-role', 'root-customizer-role'))
                    ) {
                        [pscustomobject]@{ systemuserroleid = 'association-id' }
                    }
                }
            }
        }

        $existingChanges = @(Get-SetupDataversePrincipalChanges `
                -EnvironmentUrl 'https://prod.example.com' `
                -EnvironmentName PROD `
                -ApplicationId app-id `
                -ServiceAccountUPN automation@example.com `
                -ServiceAccountBusinessUnit 'Contoso' `
                -TenantId example.com)
        $existingChanges.Count | Should -Be 1
        $existingChanges[0].Action | Should -Be 'Update'
        $existingChanges[0].Resource | Should -Be 'Dataverse service-account user'
        $existingChanges[0].Details | Should -Be "Move existing service-account user 'automation@example.com' to business unit 'Contoso'."
        ($script:principalQueries | Where-Object { $_.Table -eq 'role' -and $_.Filter.businessunitid -eq 'contoso-business-unit' }).Count | Should -Be 1
        ($script:principalQueries | Where-Object { $_.Table -eq 'systemuserroles' -and $_.Filter.roleid -eq 'contoso-admin-role' }).Count | Should -Be 1

        $script:serviceAccountInNamedBusinessUnit = $false
        $script:principalQueries.Clear()
        $changes = @(Get-SetupDataversePrincipalChanges `
                -EnvironmentUrl 'https://prod.example.com' `
                -EnvironmentName PROD `
                -ApplicationId app-id `
                -ServiceAccountUPN automation@example.com `
                -ServiceAccountBusinessUnit 'Contoso' `
                -TenantId example.com)
        $createChange = @($changes | Where-Object Resource -eq 'Dataverse service-account user')[0]
        $createChange.Action | Should -Be 'Create'
        $createChange.Details | Should -Be "Create service-account user 'automation@example.com' in business unit 'Contoso'."
        $roleChange = @($changes | Where-Object { $_.Resource -eq 'Dataverse System Administrator role' -and $_.Details -like '*service-account user*' })[0]
        $roleChange.Details | Should -Be "Assign the System Administrator role in business unit 'Contoso' to the new service-account user 'automation@example.com'."
    }

    It 'fails closed when the named service account business unit role is missing' {
        Mock Get-DataverseConnection { [pscustomobject]@{ Url = $Url } }
        Mock Get-DataverseRecord {
            switch ($TableName) {
                'businessunit' {
                    if ($FilterValues.ContainsKey('name')) {
                        [pscustomobject]@{ businessunitid = 'contoso-business-unit'; name = 'Contoso' }
                    }
                    else {
                        [pscustomobject]@{ businessunitid = 'root-business-unit'; name = 'Root' }
                    }
                }
                'role' {
                    if ($FilterValues.businessunitid -eq 'root-business-unit') {
                        [pscustomobject]@{ roleid = 'root-admin-role' }
                    }
                }
            }
        }

        {
            Get-SetupDataversePrincipalChanges `
                -EnvironmentUrl 'https://prod.example.com' `
                -EnvironmentName PROD `
                -ApplicationId app-id `
                -ServiceAccountUPN automation@example.com `
                -ServiceAccountBusinessUnit 'Contoso' `
                -TenantId example.com
        } | Should -Throw "*System Administrator role for business unit 'Contoso' was not found*"
    }
}

Describe 'Service account business unit selection' {
    It 'resolves root and named business units and rejects missing or ambiguous names' {
        Mock Get-DataverseRecord {
            if ($TableName -ne 'businessunit') { return }
            if ($FilterValues.ContainsKey('name')) {
                switch ($FilterValues.name) {
                    'Missing' { return }
                    'Duplicate' {
                        [pscustomobject]@{ businessunitid = 'bu-1'; name = 'Duplicate' }
                        [pscustomobject]@{ businessunitid = 'bu-2'; name = 'Duplicate' }
                        return
                    }
                    'Contoso' { return [pscustomobject]@{ businessunitid = 'bu-contoso'; name = 'Contoso' } }
                }
            }
            [pscustomobject]@{ businessunitid = 'bu-root'; name = 'Root' }
        }

        $root = Resolve-SetupDataverseBusinessUnit -Connection ([pscustomobject]@{}) -BusinessUnitName ''
        $root.Id | Should -Be 'bu-root'
        $root.Name | Should -Be 'Root'
        $root.IsRoot | Should -BeTrue
        $root.DisplayName | Should -Be 'the root business unit'

        $named = Resolve-SetupDataverseBusinessUnit -Connection ([pscustomobject]@{}) -BusinessUnitName ' Contoso '
        $named.Id | Should -Be 'bu-contoso'
        $named.Name | Should -Be 'Contoso'
        $named.IsRoot | Should -BeFalse
        $named.DisplayName | Should -Be "business unit 'Contoso'"

        { Resolve-SetupDataverseBusinessUnit -Connection ([pscustomobject]@{}) -BusinessUnitName 'Missing' } | Should -Throw "*business unit 'Missing' was not found*"
        { Resolve-SetupDataverseBusinessUnit -Connection ([pscustomobject]@{}) -BusinessUnitName 'Duplicate' } | Should -Throw "*Multiple business units named 'Duplicate' were found*"

        Mock Get-DataverseRecord { }
        { Resolve-SetupDataverseBusinessUnit -Connection ([pscustomobject]@{}) -BusinessUnitName '' } | Should -Throw '*root business unit was not found*'
    }

    It 'selects kept, root, and manually entered service account business units' {
        Mock Select-FromMenu { 0 }
        Read-ServiceAccountBusinessUnit -EnvironmentName 'TEST' -ExistingValue 'Contoso' | Should -Be 'Contoso'

        Mock Select-FromMenu { 1 }
        Read-ServiceAccountBusinessUnit -EnvironmentName 'TEST' -ExistingValue 'Contoso' | Should -Be ''

        Mock Select-FromMenu { 0 }
        Read-ServiceAccountBusinessUnit -EnvironmentName 'TEST' -ExistingValue '' | Should -Be ''

        Mock Select-FromMenu { 1 }
        Mock Read-TextWithDefault { ' Fabrikam ' }
        Read-ServiceAccountBusinessUnit -EnvironmentName 'TEST' -ExistingValue '' | Should -Be 'Fabrikam'

        Mock Select-FromMenu { $null }
        { Read-ServiceAccountBusinessUnit -EnvironmentName 'TEST' -ExistingValue '' } | Should -Throw '*No service account business unit selected*'
    }
}

Describe 'Dataverse access warnings during preview planning' {
    It 'shows the requirements and retries until environment inspection succeeds' {
        $script:inspectionAttempts = 0
        Mock Get-SetupDataversePrincipalChanges {
            $script:inspectionAttempts++
            if ($script:inspectionAttempts -eq 1) { throw 'HTTP 403 Forbidden' }
            [pscustomobject]@{
                Action   = 'Create'
                Resource = 'Dataverse application user'
                Target   = "$EnvironmentName ($EnvironmentUrl)"
                Details  = 'Create the missing application user.'
            }
        }
        Mock Select-FromMenu { 0 }

        $changes = @(Get-SetupDataversePrincipalChangePlan `
                -EnvironmentUrl 'https://prod.example.com' `
                -EnvironmentName PROD `
                -ApplicationId app-id `
                -ServiceAccountUPN automation@example.com `
                -ServiceAccountBusinessUnit Contoso `
                -TenantId example.com)

        $script:inspectionAttempts | Should -Be 2
        $changes.Count | Should -Be 1
        $changes[0].Resource | Should -Be 'Dataverse application user'
        Should -Invoke Get-SetupDataversePrincipalChanges -ParameterFilter { $ServiceAccountBusinessUnit -eq 'Contoso' }
        Should -Invoke Get-SetupDataversePrincipalChanges -Times 1 -Exactly -ParameterFilter { $SilentOnly }
        Should -Invoke Get-SetupDataversePrincipalChanges -Times 1 -Exactly -ParameterFilter { -not $SilentOnly }
        Should -Invoke Select-FromMenu -Times 1 -Exactly -ParameterFilter {
            $Title -like 'Warning:*' -and
            @($Items).Count -eq 2 -and
            ($PromptGuidanceLines -join ' ') -match 'HTTP 403 Forbidden' -and
            ($PromptGuidanceLines -join ' ') -match 'read access' -and
            ($PromptGuidanceLines -join ' ') -match 'deployment application user \(service principal\)' -and
            ($PromptGuidanceLines -join ' ') -match 'System Administrator and System Customizer roles' -and
            ($PromptGuidanceLines -join ' ') -match 'service account must be an enabled licensed user' -and
            ($PromptGuidanceLines -join ' ') -match 'service account.*System Administrator role'
        }
    }

    It 'continues with a review-only warning item when the user chooses not to retry' {
        Mock Get-SetupDataversePrincipalChanges { throw 'HTTP 403 Forbidden' }
        Mock Select-FromMenu { 1 }

        $changes = @(Get-SetupDataversePrincipalChangePlan `
                -EnvironmentUrl 'https://prod.example.com' `
                -EnvironmentName PROD `
                -ApplicationId app-id `
                -ServiceAccountUPN automation@example.com `
                -TenantId example.com)

        $changes.Count | Should -Be 1
        $changes[0].Action | Should -Be 'Review'
        $changes[0].Resource | Should -Be 'Dataverse environment access'
        $changes[0].Target | Should -Be 'PROD (https://prod.example.com)'
        $changes[0].Details | Should -Match 'HTTP 403 Forbidden'
        $changes[0].Details | Should -Match 'read access'
        $changes[0].Details | Should -Match 'deployment application user \(service principal\)'
        $changes[0].Details | Should -Match 'System Administrator and System Customizer roles'
        $changes[0].Details | Should -Match 'service account must be an enabled licensed user'
        $changes[0].Details | Should -Match 'service account.*System Administrator role'
    }

    It 'checks the environment on every call and continues without prompting when headless' {
        Mock Get-SetupDataversePrincipalChanges { throw 'Environment unavailable' }
        Mock Select-FromMenu { throw 'A headless run must not show the access warning menu.' }
        $script:headlessMode = $true
        try {
            $first = @(Get-SetupDataversePrincipalChangePlan `
                    -EnvironmentUrl 'https://prod.example.com' `
                    -EnvironmentName PROD `
                    -ApplicationId app-id `
                    -ServiceAccountUPN automation@example.com `
                    -TenantId example.com)
            $second = @(Get-SetupDataversePrincipalChangePlan `
                    -EnvironmentUrl 'https://prod.example.com' `
                    -EnvironmentName PROD `
                    -ApplicationId app-id `
                    -ServiceAccountUPN automation@example.com `
                    -TenantId example.com)
        }
        finally {
            Remove-Variable -Name headlessMode -Scope Script -ErrorAction SilentlyContinue
        }

        Should -Invoke Get-SetupDataversePrincipalChanges -Times 2 -Exactly
        Should -Invoke Select-FromMenu -Times 0 -Exactly
        $first[0].Action | Should -Be 'Review'
        $second[0].Action | Should -Be 'Review'
    }

    It 'accepts a valid environment URL and re-prompts after invalid input' {
        $script:environmentUrlInputs = [System.Collections.Generic.Queue[string]]::new()
        @('not-a-url', 'ftp://contoso.example.com', 'http://contoso.example.com', 'https://example-user@contoso.example.com', 'https://example.com', 'https://contoso.crm.dynamics.com/some/path?x=1') |
            ForEach-Object { $script:environmentUrlInputs.Enqueue($_) }
        $script:environmentUrlPromptGuidance = [System.Collections.Generic.List[object]]::new()
        Mock Read-TextWithDefault {
            $script:environmentUrlPromptGuidance.Add(@($PromptGuidanceLines))
            $script:environmentUrlInputs.Dequeue()
        }

        Read-SetupDataverseEnvironmentUrl -PromptGuidanceLines @('Example guidance') | Should -Be 'https://contoso.crm.dynamics.com'
        Should -Invoke Read-TextWithDefault -Times 6 -Exactly
        @($script:environmentUrlPromptGuidance[0]) | Should -Contain 'Example guidance'
        @($script:environmentUrlPromptGuidance[0]) | Should -Not -Contain 'Enter a full HTTPS Dataverse environment URL without embedded credentials, such as https://contoso.crm.dynamics.com.'
        ($script:environmentUrlPromptGuidance[5] -join ' ') | Should -Match 'Enter a full HTTPS Dataverse environment URL without embedded credentials'
        ($script:environmentUrlPromptGuidance[5] -join ' ') | Should -Match 'Example guidance'
    }

    It 'allows only supported Dataverse environment hosts' {
        foreach ($hostName in @(
                'contoso.crm.dynamics.com'
                'contoso.crm11.dynamics.com'
                'contoso.crm9.dynamics.com'
                'contoso.crm.microsoftdynamics.us'
                'contoso.crm.appsplatform.us'
                'contoso.crm.dynamics.cn'
            )) {
            Test-SetupDataverseEnvironmentHost -HostName $hostName | Should -BeTrue -Because $hostName
        }
        foreach ($hostName in @(
                'globaldisco.crm.dynamics.com'
                'contoso.crm.dynamics.com.example.invalid'
                'contoso.crm.evil.dynamics.com'
                'example.com'
            )) {
            Test-SetupDataverseEnvironmentHost -HostName $hostName | Should -BeFalse -Because $hostName
        }
    }
}

Describe 'Side-by-side diff blank lines' {
    It 'preserves added and deleted blank lines' {
        $addedRows = @(Get-SetupSideBySideDiffRow -BeforeContent 'first' -AfterContent "first`n`nlast")
        $deletedRows = @(Get-SetupSideBySideDiffRow -BeforeContent "first`n`nlast" -AfterContent 'first')

        $addedRows | Where-Object { $_.Type -eq 'Added' } | ForEach-Object RightText | Should -Contain ''
        $deletedRows | Where-Object { $_.Type -eq 'Deleted' } | ForEach-Object LeftText | Should -Contain ''
    }
}

Describe 'Azure DevOps branch-aware apply' {
    BeforeAll {
        . (Join-Path $repoRoot 'setup/azdo/branch-setup-preview-and-apply.ps1')
    }

    It 'reads existing config from the main repository working root before applying' {
        $script:branchApplyConfigPath = $null
        Mock Get-OptionalAlmConfigForSetup {
            $script:branchApplyConfigPath = $ConfigPath
            return [ordered]@{}
        }
        Mock Get-AlmSetupConfiguration { return [ordered]@{} }
        $wizardState = [pscustomobject]@{
            BranchStates = @(
                [pscustomobject]@{
                    BranchName = 'main'
                    BuildValidationEnabled = $false
                    BuildValidationEnvironmentConfiguration = $null
                    DevEnvironmentConfiguration = $null
                    DeploymentEnvironments = @()
                }
            )
            SolutionData = $null
            DataEntriesChanged = $false
            DataEntries = @()
            DataJobSettingsChanged = $false
            SolutionCheckerSettingsConfigured = $false
            AssetsAndHooksChanged = $false
            RuntimeDependenciesChanged = $false
            RuntimeDependencyDefaults = $null
            RuntimeDependencies = $null
            BuildExportTuningChanged = $false
            BuildExportTuning = $null
            PublishPlan = $null
        }

        {
            Invoke-AzDoBranchAwareSetupApply `
                -MainRepoWorkingRoot $TestDrive `
                -MainRepo ([pscustomobject]@{ Name = 'main' }) `
                -DefaultBranch 'main' `
                -AccessToken 'unused' `
                -CopyRoot $TestDrive `
                -SharedRepositoryName 'shared' `
                -SharedRepositoryRef 'main' `
                -UseAlm4DataverseExtension $false `
                -WizardState $wizardState
        } | Should -Throw '*No repository publication plan was recorded*'

        $script:branchApplyConfigPath | Should -Be (Join-Path $TestDrive 'alm-config.psd1')
    }
}

Describe 'Setup configuration and validation helpers' {
    It 'imports committed config text and resolves branch settings case-insensitively' {
        $configContent = "@{ branches = @{ main = @{ developmentEnvironment = 'Dev-main' } } }"
        $config = ConvertFrom-AlmConfigContentForSetup -ConfigContent $configContent
        $branch = Get-AlmSetupBranchConfiguration -Config $config -BranchName 'MAIN'

        $branch.developmentEnvironment | Should -Be 'Dev-main'
        (Get-AlmSetupBranchConfiguration -Config $config -BranchName 'feature').Count | Should -Be 0
        { ConvertFrom-AlmConfigContentForSetup -ConfigContent '@{ branches = ' } |
            Should -Throw '*Could not import committed alm-config.psd1 content*'
        { Get-AlmSetupBranchConfiguration -Config @{ branches = @('main') } -BranchName main } |
            Should -Throw '*branches setting in alm-config.psd1 must be a hashtable*'
    }

    It 'converts legacy branch facts, keeping only evidenced settings and copying baseline to BUILD branches' {
        $facts = @(
            [pscustomobject]@{ BranchName = 'main'; DevEnvironmentName = 'Dev-main'; DeploymentEnvironmentNames = @('TEST', 'PROD'); BuildEnvironmentName = 'Build-main' }
            [pscustomobject]@{ BranchName = 'release'; DevEnvironmentName = ''; DeploymentEnvironmentNames = @(); BuildEnvironmentName = '' }
        )
        $branches = ConvertTo-AlmLegacyBranchConfiguration -BranchFacts $facts -LegacyBaselineRelease '1.2.3'

        $branches.Keys | Should -HaveCount 2
        $branches['main'].developmentEnvironment | Should -Be 'Dev-main'
        $branches['main'].deploymentEnvironments | Should -Be @('TEST', 'PROD')
        $branches['main'].buildValidation.environmentName | Should -Be 'Build-main'
        $branches['main'].buildValidation.baselineRelease | Should -Be '1.2.3'
        $branches['release'].Count | Should -Be 0
    }

    It 'does not write baselineRelease for branches without BUILD validation' {
        $facts = @([pscustomobject]@{ BranchName = 'main'; DevEnvironmentName = ''; DeploymentEnvironmentNames = @('TEST'); BuildEnvironmentName = '' })
        $branches = ConvertTo-AlmLegacyBranchConfiguration -BranchFacts $facts -LegacyBaselineRelease '1.2.3'

        $branches['main'].Contains('buildValidation') | Should -BeFalse
        $branches['main'].deploymentEnvironments | Should -Be @('TEST')
    }

    It 'requires committed provider, source, and branch metadata before applying config' {
        $config = @{
            provider = 'GitHub'
            repository = 'owner/shared'
            ref = 'stable'
            branches = @{ main = @{} }
        }
        $validated = Assert-AlmSetupConfigurationForApply -Configuration $config -Provider GitHub
        $validated.provider | Should -Be GitHub

        { Assert-AlmSetupConfigurationForApply -Configuration $config -Provider azDO } |
            Should -Throw "*provider = 'azDO'*"
        { Assert-AlmSetupConfigurationForApply -Configuration @{ provider = 'GitHub'; ref = 'stable'; branches = @{ main = @{} } } -Provider GitHub } |
            Should -Throw "*non-empty 'repository' string*"
        { Assert-AlmSetupConfigurationForApply -Configuration @{ provider = 'GitHub'; repository = 'owner/shared'; branches = @{ main = @{} } } -Provider GitHub } |
            Should -Throw "*non-empty 'ref' string*"
        { Assert-AlmSetupConfigurationForApply -Configuration @{ provider = 'GitHub'; repository = 'owner/shared'; ref = 'stable'; branches = @{} } -Provider GitHub } |
            Should -Throw '*non-empty branches map*'
        { Assert-AlmSetupConfigurationForApply -Configuration @{ provider = 'GitHub'; repository = 'owner/shared'; ref = 'stable'; branches = @{ main = 'not-a-hashtable' } } -Provider GitHub } |
            Should -Throw "*Configuration for branch 'main'*"
    }

    It 'requires the committed source to match the source loaded by the application launcher' {
        $source = @{ Provider = 'GitHub'; Repository = 'owner/shared'; Reference = 'stable' }
        $config = @{ provider = 'GitHub'; repository = 'owner/shared'; ref = 'stable' }

        { Assert-AlmConfiguredSetupSource -Configuration $config @source } | Should -Not -Throw
        $config.ref = 'Stable'
        { Assert-AlmConfiguredSetupSource -Configuration $config @source } | Should -Throw '*Merge any local change to alm-config.psd1*'
    }

    It 'builds provider-neutral setup settings with explicit per-branch validation state' {
        $branchStates = @(
            [pscustomobject]@{
                BranchName = 'main'
                DevEnvironmentConfiguration = [pscustomobject]@{ ShortName = 'Dev-main' }
                DeploymentEnvironments = @([pscustomobject]@{ ShortName = 'TEST'; ScheduledAnalysisEnabled = $true })
                BuildValidationEnabled = $true
                BuildValidationEnvironmentConfiguration = [pscustomobject]@{ ShortName = 'Build-main' }
                BuildValidationBaselineRelease = '@TEST'
            }
            [pscustomobject]@{
                BranchName = 'feature'
                DevEnvironmentConfiguration = $null
                ExistingDevEnvironment = [pscustomobject]@{ ShortName = 'Dev-feature' }
                DeploymentEnvironments = @()
                BuildValidationEnabled = $false
                BuildValidationEnvironmentConfiguration = $null
                BuildValidationBaselineRelease = ''
            }
            [pscustomobject]@{
                BranchName = 'legacy'
                ExistingDevEnvironment = [pscustomobject]@{ ShortName = 'Dev-legacy' }
                DeploymentEnvironments = @()
            }
        )

        $settings = Get-AlmSetupConfiguration -Provider GitHub -Repository owner/shared -Ref stable `
            -BranchStates $branchStates -ProviderOptions @{ GitHubUseEnvironments = $true }

        $settings.provider | Should -Be GitHub
        $settings.repository | Should -Be owner/shared
        $settings.ref | Should -Be stable
        $settings.GitHubUseEnvironments | Should -BeTrue
        $settings.branches.main.developmentEnvironment | Should -Be Dev-main
        $settings.branches.main.deploymentEnvironments | Should -Be @('TEST')
        $settings.branches.main.scheduledAnalysisEnvironments | Should -Be @('TEST')
        $settings.branches.main.buildValidation.environmentName | Should -Be Build-main
        $settings.branches.main.buildValidation.baselineRelease | Should -Be '@TEST'
        $settings.branches.feature.developmentEnvironment | Should -Be ''
        $settings.branches.feature.buildValidation.environmentName | Should -Be ''
        $settings.branches.feature.buildValidation.baselineRelease | Should -Be ''
        $settings.branches.legacy.developmentEnvironment | Should -Be Dev-legacy
    }

    It 'writes a changed cloud from the setup configuration setting map' {
        $branchStates = @(
            [pscustomobject]@{
                BranchName = 'main'
                DevEnvironmentConfiguration = [pscustomobject]@{ ShortName = 'Dev-main' }
                DeploymentEnvironments = @()
            }
        )

        $settings = Get-AlmSetupConfiguration -Provider GitHub -Repository owner/shared -Ref stable `
            -BranchStates $branchStates -ConfigurationSettings @{ cloud = 'usgov' }

        $settings.cloud | Should -Be 'usgov'
    }

    It 'validates scheduled analysis environment names against deployment targets' {
        $branchConfiguration = @{
            scheduledAnalysisEnvironments = @('test')
        }
        Get-AlmSetupScheduledAnalysisEnvironmentName `
            -BranchConfiguration $branchConfiguration `
            -BranchName main `
            -DeploymentEnvironmentNames @('TEST', 'PROD') | Should -Be @('test')

        { Get-AlmSetupScheduledAnalysisEnvironmentName `
                -BranchConfiguration @{ scheduledAnalysisEnvironments = @('DEV') } `
                -BranchName main `
                -DeploymentEnvironmentNames @('TEST') } |
            Should -Throw '*not in deploymentEnvironments*'
        { Get-AlmSetupScheduledAnalysisEnvironmentName `
                -BranchConfiguration @{ scheduledAnalysisEnvironments = @('TEST', 'test') } `
                -BranchName main `
                -DeploymentEnvironmentNames @('TEST') } |
            Should -Throw '*duplicate environment*'
    }

    It 'updates provider and branch setup settings while preserving unrelated configuration' {
        $configPath = Join-Path $TestDrive 'setup-settings.psd1'
        Set-Content -LiteralPath $configPath -Value @'
@{
    # Keep this comment and the application-specific entries.
    provider = 'GitHub'
    repository = 'old/repository'
    customSetting = 'keep'
    branches = @{
        main = @{
            deploymentEnvironments = @('OLD')
            scheduledAnalysisEnvironments = @('OLD')
        }
    }
}
'@
        $settings = [ordered]@{
            provider = 'azDO'
            repository = 'shared'
            ref = 'stable'
            azDOUseAlm4DataverseExtension = $true
            branches = [ordered]@{
                main = [ordered]@{
                    developmentEnvironment = 'Dev-main'
                    deploymentEnvironments = @('TEST', 'PROD')
                    scheduledAnalysisEnvironments = @('TEST')
                    buildValidation = [ordered]@{
                        environmentName = 'Build-main'
                        baselineRelease = '@TEST'
                    }
                }
            }
        }

        Set-AlmConfigSetupSettingsInFile -ConfigPath $configPath -Settings $settings | Should -BeTrue

        $config = Get-AlmConfigForSetup -ConfigPath $configPath
        $config.provider | Should -Be azDO
        $config.repository | Should -Be shared
        $config.ref | Should -Be stable
        $config.azDOUseAlm4DataverseExtension | Should -BeTrue
        $config.branches.main.developmentEnvironment | Should -Be Dev-main
        $config.branches.main.deploymentEnvironments | Should -Be @('TEST', 'PROD')
        $config.branches.main.scheduledAnalysisEnvironments | Should -Be @('TEST')
        $config.branches.main.buildValidation.environmentName | Should -Be Build-main
        $config.branches.main.buildValidation.baselineRelease | Should -Be '@TEST'
        $config.customSetting | Should -Be keep
        (Get-Content -LiteralPath $configPath -Raw) | Should -Match 'Keep this comment'
        Set-AlmConfigSetupSettingsInFile -ConfigPath $configPath -Settings $settings | Should -BeFalse
    }

    It 'leaves nested settings byte-identical when only key order would change' {
        $configPath = Join-Path $TestDrive 'nested-order-settings.psd1'
        Set-Content -LiteralPath $configPath -Value @'
@{
    d365Apps = @(
        @{ uniqueName = 'msdyn_SalesApp'; minimumVersion = '1.0.0.0' }
    )
}
'@
        $originalContent = Get-Content -LiteralPath $configPath -Raw
        $configuration = Get-AlmConfigForSetup -ConfigPath $configPath
        $settings = @{
            d365Apps = @(Get-SetupD365AppConfiguration -Configuration $configuration)
        }

        Set-AlmConfigSetupSettingsInFile -ConfigPath $configPath -Settings $settings | Should -BeFalse

        (Get-Content -LiteralPath $configPath -Raw) | Should -BeExactly $originalContent
    }

    It 'rejects non-string dictionary keys instead of losing or merging their values' {
        { ConvertTo-SetupPowerShellDataLiteral -Value @{ 1 = 'one' } } |
            Should -Throw '*Dictionary keys must be strings*'

        $collidingKeys = @{}
        $collidingKeys[1] = 'one'
        $collidingKeys['1'] = 'uno'
        { ConvertTo-SetupPowerShellDataLiteral -Value $collidingKeys } |
            Should -Throw '*Dictionary keys must be strings*'
    }

    It 'rejects unsupported setup setting values and returns empty state for a missing config' {
        $missingConfigPath = Join-Path $TestDrive 'missing-setup-config.psd1'
        (Get-AlmConfigForSetup -ConfigPath $missingConfigPath).Count | Should -Be 0
        $configPath = Join-Path $TestDrive 'unsupported-setup-value.psd1'
        Set-Content -LiteralPath $configPath -Value "@{ provider = 'GitHub' }"
        { Set-AlmConfigSetupSettingsInFile -ConfigPath $configPath -Settings @{ provider = [datetime]'2020-01-01' } } |
            Should -Throw '*Unsupported ALM configuration data value type*'
    }

    It 'treats an unreadable configuration as empty during artifact generation' {
        $configPath = Join-Path $TestDrive 'unreadable-output-config.psd1'
        Set-Content -LiteralPath $configPath -Value 'old config'
        (Get-OptionalAlmConfigForSetup -ConfigPath $configPath).Count | Should -Be 0
        (Get-OptionalAlmConfigForSetup -ConfigPath (Join-Path $TestDrive 'missing-output-config.psd1')).Count | Should -Be 0
    }

    It 'declares the emitted branch-mapping element type for both strategies' -ForEach @(
        @{ Strategy = 'Simple'; ExpectedCount = 1 }
        @{ Strategy = 'GitflowLike'; ExpectedCount = 3 }
    ) {
        $environment = [pscustomobject]@{ ShortName = 'prod'; FriendlyName = 'Production' }
        $mappings = @(Get-DefaultBranchEnvironmentMappingsFromStrategy -Strategy $Strategy -EnvironmentConfigurations @($environment))
        $mappings.Count | Should -Be $ExpectedCount
        $declaredTypes = @((Get-Command Get-DefaultBranchEnvironmentMappingsFromStrategy).OutputType.Type)
        $declaredTypes | Should -Contain ([object[]])
        foreach ($mapping in $mappings) {
            $mapping | Should -BeOfType ([pscustomobject])
            @($declaredTypes | Where-Object { $_.IsInstanceOfType($mapping) }).Count | Should -BeGreaterThan 0
        }
    }

    It 'reads optional dictionary and object values under strict mode without losing false or zero' {
        Set-StrictMode -Version Latest
        Get-OptionalObjectPropertyValue -InputObject $null -PropertyName key | Should -BeNullOrEmpty
        Get-OptionalObjectPropertyValue -InputObject @{} -PropertyName key | Should -BeNullOrEmpty
        Get-OptionalObjectPropertyValue -InputObject ([pscustomobject]@{ other = 1 }) -PropertyName key | Should -BeNullOrEmpty
        Get-OptionalObjectPropertyValue -InputObject @{ key = $false } -PropertyName key | Should -BeFalse
        Get-OptionalObjectPropertyValue -InputObject ([ordered]@{ key = 'ordered' }) -PropertyName key | Should -Be ordered
        Get-OptionalObjectPropertyValue -InputObject ([ordered]@{ other = 1 }) -PropertyName key | Should -BeNullOrEmpty
        Get-OptionalObjectPropertyValue -InputObject ([pscustomobject]@{ key = 0 }) -PropertyName key | Should -Be 0
        ConvertTo-SpectreMarkupLiteral '[value]' | Should -Be '[[value]]'
        ConvertTo-SpectreMarkupLiteral $null | Should -Be ''
    }

    It 'normalizes branch names, URLs, credential names, tenant identifiers, and docs links' {
        ConvertFrom-GitRefToBranchName 'refs/heads/topic' | Should -Be topic
        ConvertFrom-GitRefToBranchName main | Should -Be main
        ConvertTo-UrlSafeName ' /test feature// ' | Should -Be test-feature
        ConvertTo-NormalizedEnvironmentUrl ' https://example.com/path/?query=1 ' | Should -Be 'https://example.com'
        ConvertTo-NormalizedEnvironmentUrl 'invalid/' | Should -Be invalid
        ConvertTo-NormalizedEnvironmentUrl 'ftp://example.com/' | Should -Be 'ftp://example.com'
        ConvertTo-NormalizedEnvironmentUrl '' | Should -BeNullOrEmpty
        Test-IsValidTenantIdentifier 'example.onmicrosoft.com' | Should -BeTrue
        Test-IsValidTenantIdentifier '00000000-0000-0000-0000-000000000001' | Should -BeTrue
        Test-IsValidTenantIdentifier ' ' | Should -BeFalse
        { Assert-ValidTenantIdentifier -TenantIdentifier invalid -Source TestTenant } | Should -Throw '*TestTenant*is invalid*'
        Assert-ValidTenantIdentifier -TenantIdentifier example.com
        Get-Alm4DataverseDocUrl -RelativePath '/docs\config' -Ref main | Should -Be 'https://alm4dataverse.github.io/latest/config/'
        Get-Alm4DataverseDocUrl -RelativePath 'docs/setup/automated-setup.md' -Ref stable | Should -Be 'https://alm4dataverse.github.io/stable/setup/automated-setup/'
        Get-Alm4DataverseDocUrl -RelativePath 'docs/setup/automated-setup.md' -Ref v1.38.0 | Should -Be 'https://alm4dataverse.github.io/v1.38.0/setup/automated-setup/'
        Get-Alm4DataverseDocUrl -RelativePath 'docs/config/alm-config.md#hooks' -Ref 1.37.1 | Should -Be 'https://alm4dataverse.github.io/v1.37.1/config/alm-config/#hooks'
        Get-Alm4DataverseDocUrl -RelativePath 'docs/README.md' -Ref v1.38.0 | Should -Be 'https://alm4dataverse.github.io/v1.38.0/'
        Get-Alm4DataverseDocumentationRef | Should -Be stable
        Get-DefaultSetupBranchName -BaseBranch '///' -Context '///' | Should -Match '^alm4dataverse/setup-main-\d{14}$'
    }

    It 'summarizes credentials without exposing any secret fields' {
        Get-CredentialSummaryText $null | Should -Be ''
        Get-CredentialSummaryText ([pscustomobject]@{ Name = 'Connection'; IsExistingServiceConnection = $true; Secret = 'fake-secret' }) | Should -Be 'Existing service connection - Connection'
        Get-CredentialSummaryText ([pscustomobject]@{ IsExistingServiceConnection = $true }) | Should -Be 'Existing service connection'
        Get-CredentialSummaryText ([pscustomobject]@{ ApplicationId = 'app-id'; AuthType = 'Federated'; Secret = 'fake-secret' }) | Should -Be 'Federated - app-id'
        Get-CredentialSummaryText ([pscustomobject]@{}) | Should -Be Credential
    }

    It 'creates or replaces solution selections while preserving unrelated configuration' -ForEach @(
        @{ Initial = '@{ assets = @("data") }' }
        @{ Initial = '@{ assets = @("data"); solutions = @(@{ name = "Old" }) }' }
    ) {
        Set-StrictMode -Version Latest
        $configPath = Join-Path $TestDrive ([guid]::NewGuid().ToString('N') + '.psd1')
        Set-Content $configPath -Value $Initial
        $solutions = @(@{ name = "O'Brien"; deployUnmanaged = $true }, @{ name = 'Managed' })
        Set-AlmConfigSolutionsInFile -ConfigPath $configPath -Solutions $solutions | Should -BeTrue
        $config = Import-PowerShellDataFile $configPath
        $config.assets | Should -Be @('data')
        $config.solutions[0].name | Should -Be "O'Brien"
        $config.solutions[0].deployUnmanaged | Should -BeTrue
        $config.solutions[1].ContainsKey('deployUnmanaged') | Should -BeFalse
        Set-AlmConfigSolutionsInFile -ConfigPath $configPath -Solutions $solutions | Should -BeFalse
    }

    It 'preserves existing per-solution mappings and custom properties when replacing selections' {
        $configPath = Join-Path $TestDrive 'mapped-solutions.psd1'
        # Deliberately mix retired solution-level keys with supported inline entries:
        # refreshing selection must drop the former without discarding mapping metadata.
        Set-Content -LiteralPath $configPath -Value @'
@{
    solutions = @(
        @{
            name = 'PluginSolution'
            mappingFile = 'legacy-mapping.xml'
            buildCommands = @(@{ executable = 'dotnet'; arguments = @('build') })
            mappings = @(
                @{
                    type = 'FileToFile'
                    source = 'plugins/Example.dll'
                    destination = 'PluginAssemblies/Example.dll'
                    buildCommand = @{
                        executable = 'dotnet'
                        arguments = @('build', 'plugins/Example.csproj')
                    }
                }
            )
            customSetting = @{ keep = $true }
        }
        @{ name = 'UnselectedSolution'; mappings = @() }
    )
}
'@

        Set-AlmConfigSolutionsInFile -ConfigPath $configPath -Solutions @(
            @{ name = 'PluginSolution'; deployUnmanaged = $true }
        ) | Should -BeTrue

        $solution = (Import-PowerShellDataFile -LiteralPath $configPath).solutions[0]
        $solution.mappings[0].type | Should -Be 'FileToFile'
        $solution.mappings[0].source | Should -Be 'plugins/Example.dll'
        $solution.mappings[0].destination | Should -Be 'PluginAssemblies/Example.dll'
        $solution.mappings[0].buildCommand.arguments | Should -Be @('build', 'plugins/Example.csproj')
        $solution.customSetting.keep | Should -BeTrue
        $solution.deployUnmanaged | Should -BeTrue
        $solution.ContainsKey('mappingFile') | Should -BeFalse
        $solution.ContainsKey('buildCommands') | Should -BeFalse
        (Import-PowerShellDataFile -LiteralPath $configPath).solutions.Count | Should -Be 1
    }

    It 'writes and clears advanced solution settings while preserving mapping and custom properties' {
        $configPath = Join-Path $TestDrive 'advanced-solutions.psd1'
        Set-Content -LiteralPath $configPath -Value @'
@{
    solutions = @(
        @{
            name = 'Example'
            customSolution = 'keep'
            mappings = @(@{ type = 'FileToFile'; source = 'a'; destination = 'b' })
        }
    )
}
'@

        Set-AlmConfigSolutionsInFile -ConfigPath $configPath -Solutions @(
            @{
                name                       = 'Example'
                mappings                   = @(@{ type = 'FileToFile'; source = 'a'; destination = 'b' })
                codeApps                   = @('apps/Portal')
                codeAppPublishMethod       = 'pac'
                serviceAccountUpnConfigKey = 'PortalUpn'
                solutionCheck              = @{ enabled = $false; ruleSet = 'none' }
            }
        ) | Should -BeTrue

        $solution = (Import-PowerShellDataFile -LiteralPath $configPath).solutions[0]
        $solution.customSolution | Should -Be keep
        $solution.mappings[0].destination | Should -Be b
        $solution.codeApps | Should -Be @('apps/Portal')
        $solution.codeAppPublishMethod | Should -Be pac
        $solution.serviceAccountUpnConfigKey | Should -Be PortalUpn
        $solution.solutionCheck.enabled | Should -BeFalse
        $solution.solutionCheck.ruleSet | Should -Be none

        # The editor clears optional advanced settings with explicit nulls or empty
        # collections so a property that was present in the file is removed.
        Set-AlmConfigSolutionsInFile -ConfigPath $configPath -Solutions @(
            @{
                name                       = 'Example'
                codeApps                   = @()
                serviceAccountUpnConfigKey = $null
                solutionCheck              = $null
            }
        ) | Should -BeTrue

        $solution = (Import-PowerShellDataFile -LiteralPath $configPath).solutions[0]
        $solution.customSolution | Should -Be keep
        $solution.ContainsKey('codeApps') | Should -BeFalse
        $solution.ContainsKey('serviceAccountUpnConfigKey') | Should -BeFalse
        $solution.ContainsKey('solutionCheck') | Should -BeFalse

        {
            Set-AlmConfigSolutionsInFile -ConfigPath $configPath -Solutions @(
                @{ name = 'Example'; codeAppPublishMethod = 'invalid' }
            )
        } | Should -Throw '*codeAppPublishMethod*invalid*'
    }

    It 'writes managed identity entries and preserves an explicit empty assertion' {
        $configPath = Join-Path $TestDrive 'managed-identities-solutions.psd1'
        Set-Content -LiteralPath $configPath -Value @'
@{
    solutions = @(
        @{
            name = 'Example'
            customSolution = 'keep'
            managedIdentities = @(
                @{
                    name = 'old'
                    applicationId = '$(OLD_APP_ID)'
                }
            )
        }
    )
}
'@

        Set-AlmConfigSolutionsInFile -ConfigPath $configPath -Solutions @(
            @{
                name = 'Example'
                managedIdentities = @(
                    @{
                        name = 'contoso-keyvault'
                        applicationId = '$(CONTOSO_KEYVAULT_APP_ID)'
                        certificatePath = 'certs/signing.cer'
                        component = @{ type = 'PluginPackage'; name = 'contoso_Contoso.Plugins' }
                    }
                )
            }
        ) | Should -BeTrue

        $solution = (Import-PowerShellDataFile -LiteralPath $configPath).solutions[0]
        $solution.customSolution | Should -Be keep
        $solution.managedIdentities.Count | Should -Be 1
        $solution.managedIdentities[0].name | Should -Be contoso-keyvault
        $solution.managedIdentities[0].applicationId | Should -Be '$(CONTOSO_KEYVAULT_APP_ID)'
        $solution.managedIdentities[0].certificatePath | Should -Be certs/signing.cer
        $solution.managedIdentities[0].component.type | Should -Be PluginPackage

        Set-AlmConfigSolutionsInFile -ConfigPath $configPath -Solutions @(
            @{ name = 'Example'; managedIdentities = @() }
        ) | Should -BeTrue

        $solution = (Import-PowerShellDataFile -LiteralPath $configPath).solutions[0]
        $solution.ContainsKey('managedIdentities') | Should -BeTrue
        $solution.managedIdentities.Count | Should -Be 0

        Set-AlmConfigSolutionsInFile -ConfigPath $configPath -Solutions @(
            @{ name = 'Example'; managedIdentities = $null }
        ) | Should -BeTrue

        $solution = (Import-PowerShellDataFile -LiteralPath $configPath).solutions[0]
        $solution.ContainsKey('managedIdentities') | Should -BeFalse
    }

    It 'adds a managed identity through the setup editor' {
        $settings = @{ Example = @{ name = 'Example' } }
        $script:managedIdentityMenuCalls = 0
        Mock Select-FromMenu {
            $script:managedIdentityMenuCalls++
            if ($script:managedIdentityMenuCalls -eq 1) {
                return [array]::IndexOf(@($Items), 'Add a managed identity')
            }
            if ($script:managedIdentityMenuCalls -eq 2) {
                return [array]::IndexOf(@($Items), 'Save and return')
            }
            if ($script:managedIdentityMenuCalls -eq 3) {
                return [array]::IndexOf(@($Items), 'Done')
            }
            throw 'Unexpected managed identity editor menu call.'
        }
        Mock Read-TextWithDefault { 'contoso-keyvault' }

        Invoke-SetupManagedIdentitySettingsEditor `
            -Solution @{ name = 'Example' } `
            -SolutionSettings $settings `
            -RepositoryRoot $TestDrive

        $settings['Example'].managedIdentities.Count | Should -Be 1
        $settings['Example'].managedIdentities[0].name | Should -Be contoso-keyvault
        $settings['Example'].managedIdentities[0].applicationId | Should -Be '$(CONTOSO_KEYVAULT_APP_ID)'
    }

    It 'edits a managed identity name and application ID through the setup editor' {
        $settings = @{ Example = @{ name = 'Example'; managedIdentities = @(@{
                        name = 'old'
                        applicationId = '$(OLD_APP_ID)'
                        customIdentity = 'keep'
                        component = @{ type = 'PluginPackage'; name = 'contoso_Contoso.Plugins'; customComponent = 'keep' }
                    }) } }
        $script:managedIdentityEditMenuCalls = 0
        Mock Select-FromMenu {
            $script:managedIdentityEditMenuCalls++
            switch ($script:managedIdentityEditMenuCalls) {
                1 { return [array]::IndexOf(@($Items), (@($Items) | Where-Object { $_ -like 'old*' } | Select-Object -First 1)) }
                2 { return [array]::IndexOf(@($Items), (@($Items) | Where-Object { $_ -like 'Name:*' } | Select-Object -First 1)) }
                3 { return [array]::IndexOf(@($Items), (@($Items) | Where-Object { $_ -like 'Application ID:*' } | Select-Object -First 1)) }
                4 { return [array]::IndexOf(@($Items), 'Save and return') }
                5 { return [array]::IndexOf(@($Items), 'Done') }
                default { throw 'Unexpected managed identity editor menu call.' }
            }
        }
        $script:managedIdentityEditAnswers = [System.Collections.Queue]::new()
        $script:managedIdentityEditAnswers.Enqueue('renamed')
        $script:managedIdentityEditAnswers.Enqueue('$(NEW_APP_ID)')
        Mock Read-TextWithDefault { $script:managedIdentityEditAnswers.Dequeue() }

        Invoke-SetupManagedIdentitySettingsEditor `
            -Solution @{ name = 'Example' } `
            -SolutionSettings $settings `
            -RepositoryRoot $TestDrive

        $settings['Example'].managedIdentities[0].name | Should -Be renamed
        $settings['Example'].managedIdentities[0].applicationId | Should -Be '$(NEW_APP_ID)'
        $settings['Example'].managedIdentities[0].customIdentity | Should -Be keep
        $settings['Example'].managedIdentities[0].component.customComponent | Should -Be keep
    }

    It 'asserts that a solution has no managed identities through the setup editor' {
        $settings = @{ Example = @{ name = 'Example'; managedIdentities = @(@{ name = 'old'; applicationId = '$(OLD)' }) } }
        $script:managedIdentityAssertMenuCalls = 0
        Mock Select-FromMenu {
            $script:managedIdentityAssertMenuCalls++
            if ($script:managedIdentityAssertMenuCalls -eq 1) {
                return [array]::IndexOf(@($Items), 'Assert this solution has no managed identities')
            }
            if ($script:managedIdentityAssertMenuCalls -eq 2) {
                return [array]::IndexOf(@($Items), 'Done')
            }
            throw 'Unexpected managed identity editor menu call.'
        }

        Invoke-SetupManagedIdentitySettingsEditor `
            -Solution @{ name = 'Example' } `
            -SolutionSettings $settings `
            -RepositoryRoot $TestDrive

        $settings['Example'].Contains('managedIdentities') | Should -BeTrue
        @($settings['Example'].managedIdentities).Count | Should -Be 0
    }

    It 'hides managed identity setup controls when the target version does not support them' {
        $previousProfile = Get-Variable -Name SetupVersionProfile -Scope Script -ErrorAction SilentlyContinue
        try {
            $script:SetupVersionProfile = Resolve-AlmVersionProfile -Ref 'v1.28.0'
            $items = @(Get-SetupSolutionAdvancedSettingsMenuItems -Entry @{ managedIdentities = @(@{ name = 'contoso-keyvault' }) } -ManagedIdentityWarningCount 2)
            @($items | Where-Object { $_ -like 'Managed identities:*' }).Count | Should -Be 0
            $summary = Get-SetupSolutionAdvancedSettingsSummary -Entry @{ managedIdentities = @(@{ name = 'contoso-keyvault' }) }
            $summary | Should -Not -Match 'managed identities'
            (Test-SetupVersionCapabilitySupported -Capability 'managed-identities') | Should -BeFalse
            $script:SetupVersionProfile = Resolve-AlmVersionProfile -Ref 'v1.37.1'
            (Test-SetupVersionCapabilitySupported -Capability 'managed-identities') | Should -BeTrue
        }
        finally {
            if ($null -ne $previousProfile) {
                Set-Variable -Name SetupVersionProfile -Scope Script -Value $previousProfile.Value
            }
            else {
                Remove-Variable -Name SetupVersionProfile -Scope Script -ErrorAction SilentlyContinue
            }
        }
    }

    It 'renders configured managed identities as a table with row actions' {
        $settings = @{ Example = @{ name = 'Example'; managedIdentities = @(@{
                        name                     = 'contoso-keyvault'
                        applicationId            = '$(KEYVAULT_APP_ID)'
                        version                  = 2
                        federatedCredentialCheck = 'error'
                        component                = @{ type = 'PluginPackage'; name = 'contoso_Contoso.Plugins' }
                    }) } }
        $script:managedIdentityTableSections = @()
        Mock Select-FromMenu {
            $script:managedIdentityTableSections = @($MenuSections)
            return [array]::IndexOf(@($Items), 'Done')
        }

        Invoke-SetupManagedIdentitySettingsEditor `
            -Solution @{ name = 'Example' } `
            -SolutionSettings $settings `
            -RepositoryRoot $TestDrive

        $table = @($script:managedIdentityTableSections | Where-Object { $_.Title -eq 'Configured identities' })
        $table.Count | Should -Be 1
        $table[0].Columns | Should -Be @('Identity', 'Application ID', 'Component', 'Version', 'FIC check', 'Warnings')
        @($table[0].Rows[0].Cells)[0..4] | Should -Be @('contoso-keyvault', '$(KEYVAULT_APP_ID)', "PluginPackage 'contoso_Contoso.Plugins'", '2', 'error')
        $table[0].Rows[0].Cells[5] | Should -Match '^\d+$'
        $table[0].Rows[0].Actions.Name | Should -Contain 'Remove'
    }

    It 'removes a managed identity through the table row action' {
        $settings = @{ Example = @{ name = 'Example'; managedIdentities = @(
                    @{ name = 'old'; applicationId = '$(OLD)' }
                    @{ name = 'keep'; applicationId = '$(KEEP)' }
                ) } }
        $script:managedIdentityRemoveMenuCalls = 0
        Mock Select-FromMenu {
            $script:managedIdentityRemoveMenuCalls++
            if ($script:managedIdentityRemoveMenuCalls -eq 1) {
                # Row-action indexes address the full menu, where item 0 is the Add
                # action, so index 1 is the first configured identity.
                return [pscustomobject]@{ Kind = 'RowAction'; Index = 1; Action = 'Remove' }
            }
            if ($script:managedIdentityRemoveMenuCalls -eq 2) {
                return [array]::IndexOf(@($Items), 'Done')
            }
            throw 'Unexpected managed identity editor menu call.'
        }
        Mock Read-YesNo { $true }

        Invoke-SetupManagedIdentitySettingsEditor `
            -Solution @{ name = 'Example' } `
            -SolutionSettings $settings `
            -RepositoryRoot $TestDrive

        $remaining = @($settings['Example'].managedIdentities)
        $remaining.Count | Should -Be 1
        $remaining[0].name | Should -Be 'keep'
    }

    Describe 'Managed identity setup diagnostics' {
        BeforeAll {
            function New-SetupManagedIdentitySourceFixture {
                [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Test fixture writes only under the Pester TestDrive.')]
                param(
                    [Parameter(Mandatory)][string]$RepositoryRoot,
                    [string]$RecordName = 'contoso-keyvault',
                    [switch]$SkipRecord,
                    [switch]$SkipBinding
                )

                $solutionRoot = Join-Path $RepositoryRoot 'solutions/Example'
                $identityRoot = Join-Path $solutionRoot 'managedidentities'
                $packageRoot = Join-Path $solutionRoot 'pluginpackages/contoso_Contoso.Plugins'
                New-Item -ItemType Directory -Path $identityRoot, $packageRoot -Force | Out-Null
                if (-not $SkipRecord) {
                    Set-Content -LiteralPath (Join-Path $identityRoot "$RecordName.meta.xml") -Value @"
<?xml version="1.0" encoding="utf-8"?>
<managedidentity managedidentityid="9d01f8c0-84c3-4d48-b430-ed8c6e64647e">
  <name>$RecordName</name>
</managedidentity>
"@
                }
                if (-not $SkipBinding) {
                    Set-Content -LiteralPath (Join-Path $packageRoot 'pluginpackage.xml') -Value @'
<?xml version="1.0" encoding="utf-8"?>
<pluginpackage uniquename="contoso_Contoso.Plugins">
  <managedidentityid><managedidentityid>9d01f8c0-84c3-4d48-b430-ed8c6e64647e</managedidentityid></managedidentityid>
</pluginpackage>
'@
                }
                Set-Content -LiteralPath (Join-Path $RepositoryRoot 'alm-config.psd1') -Value @'
@{
    branches = @{
        main = @{
            developmentEnvironment = 'DEV'
            deploymentEnvironments = @('TEST', 'PROD')
        }
    }
}
'@
            }

            function New-SetupManagedIdentityTestEntry {
                [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Test helper returns an in-memory hashtable and changes no state.')]
                param(
                    [string]$ApplicationId = '$(CONTOSO_KEYVAULT_APP_ID)',
                    [string]$CheckMode = 'warn',
                    [string]$CertificatePath = '',
                    [switch]$NoComponent
                )

                $identity = @{
                    name          = 'contoso-keyvault'
                    applicationId = $ApplicationId
                }
                if ($CheckMode -ne 'warn') {
                    $identity['federatedCredentialCheck'] = $CheckMode
                }
                if (-not [string]::IsNullOrWhiteSpace($CertificatePath)) {
                    $identity['certificatePath'] = $CertificatePath
                }
                if (-not $NoComponent) {
                    $identity['component'] = @{
                        type = 'PluginPackage'
                        name = 'contoso_Contoso.Plugins'
                    }
                }
                return @{
                    name              = 'Example'
                    managedIdentities = @($identity)
                }
            }
        }

        BeforeEach {
            $script:managedIdentityRepositoryRoot = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
            New-SetupManagedIdentitySourceFixture -RepositoryRoot $script:managedIdentityRepositoryRoot
        }

        It 'lists required environment variables with configured targets' {
            $entry = New-SetupManagedIdentityTestEntry
            $diagnostics = @(Get-SetupManagedIdentityDiagnostics -SolutionName Example -SolutionEntry $entry -RepositoryRoot $script:managedIdentityRepositoryRoot)
            $variableDiagnostics = @($diagnostics | Where-Object { $_.Code -eq 'ManagedIdentityEnvironmentVariable' })
            $variableDiagnostics.Count | Should -Be 1
            $variableDiagnostics[0].Message | Should -Match 'CONTOSO_KEYVAULT_APP_ID'
            $variableDiagnostics[0].Message | Should -Match 'DEV'
            $variableDiagnostics[0].Message | Should -Match 'TEST'
            $variableDiagnostics[0].Message | Should -Match 'PROD'
        }

        It 'warns when every environment would share a literal application ID' {
            $entry = New-SetupManagedIdentityTestEntry -ApplicationId '11111111-1111-1111-1111-111111111111'
            $diagnostics = @(Get-SetupManagedIdentityDiagnostics -SolutionName Example -SolutionEntry $entry -RepositoryRoot $script:managedIdentityRepositoryRoot)
            @($diagnostics | Where-Object { $_.Code -eq 'ManagedIdentitySharedApplicationId' }).Count | Should -Be 1
        }

        It 'warns when error FIC verification has no certificate' {
            $entry = New-SetupManagedIdentityTestEntry -CheckMode 'error'
            $diagnostics = @(Get-SetupManagedIdentityDiagnostics -SolutionName Example -SolutionEntry $entry -RepositoryRoot $script:managedIdentityRepositoryRoot)
            @($diagnostics | Where-Object { $_.Code -eq 'ManagedIdentityErrorCheckWithoutCertificate' }).Count | Should -Be 1
        }

        It 'warns when the record is missing from the solution source' {
            $repositoryRoot = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
            New-SetupManagedIdentitySourceFixture -RepositoryRoot $repositoryRoot -RecordName 'other-identity'
            $entry = New-SetupManagedIdentityTestEntry
            $diagnostics = @(Get-SetupManagedIdentityDiagnostics -SolutionName Example -SolutionEntry $entry -RepositoryRoot $repositoryRoot)
            @($diagnostics | Where-Object { $_.Code -eq 'ManagedIdentityRecordMissing' }).Count | Should -Be 1
        }

        It 'warns when the component is not bound in the solution source' {
            $repositoryRoot = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
            New-SetupManagedIdentitySourceFixture -RepositoryRoot $repositoryRoot -SkipBinding
            $entry = New-SetupManagedIdentityTestEntry
            $diagnostics = @(Get-SetupManagedIdentityDiagnostics -SolutionName Example -SolutionEntry $entry -RepositoryRoot $repositoryRoot)
            @($diagnostics | Where-Object { $_.Code -eq 'ManagedIdentityComponentUnbound' }).Count | Should -Be 1
        }

        It 'warns when the source contains an identity but the setting is absent' {
            $entry = @{ name = 'Example' }
            $diagnostics = @(Get-SetupManagedIdentityDiagnostics -SolutionName Example -SolutionEntry $entry -RepositoryRoot $script:managedIdentityRepositoryRoot)
            @($diagnostics | Where-Object { $_.Code -eq 'ManagedIdentitySettingMissing' }).Count | Should -Be 1
        }

        It 'reports no source warnings for a valid entry' {
            $entry = New-SetupManagedIdentityTestEntry
            $diagnostics = @(Get-SetupManagedIdentityDiagnostics -SolutionName Example -SolutionEntry $entry -RepositoryRoot $script:managedIdentityRepositoryRoot)
            @($diagnostics | Where-Object { $_.Code -ne 'ManagedIdentityEnvironmentVariable' }).Count | Should -Be 0
        }

        It 'includes the required variable in the setup map warning summary' {
            $entry = New-SetupManagedIdentityTestEntry
            $summary = Get-SetupManagedIdentityWarningSummary -Solutions @($entry) -RepositoryRoot $script:managedIdentityRepositoryRoot
            $summary | Should -Match 'CONTOSO_KEYVAULT_APP_ID'
            $summary | Should -Match 'Open Advanced settings'
        }

        It 'shows the managed identity warning count in the advanced settings menu' {
            $items = @(Get-SetupSolutionAdvancedSettingsMenuItems -Entry @{ managedIdentities = @(@{ name = 'contoso-keyvault' }) } -ManagedIdentityWarningCount 2)
            $items | Should -Contain 'Managed identities: 1 (2 warning(s))'
        }

        It 'renders the managed identity diagnostics table with the preview rule ID' {
            $diagnostics = @(
                [pscustomobject]@{
                    Severity     = 'Warning'
                    RuleId       = 'ALM-005'
                    IdentityName = 'contoso-keyvault'
                    Message      = 'Set CONTOSO_KEYVAULT_APP_ID in TEST.'
                }
            )
            { Show-SetupManagedIdentityDiagnostics -SolutionName Example -Diagnostics $diagnostics } | Should -Not -Throw

            $script:managedIdentityReviewBlock = $null
            Mock Get-SetupWebHost { return [pscustomobject]@{} }
            Mock Add-SetupWebContentBlock { param($Block) $script:managedIdentityReviewBlock = $Block }
            Show-SetupManagedIdentityDiagnostics -SolutionName Example -Diagnostics $diagnostics
            $script:managedIdentityReviewBlock.columns | Should -Be @('Severity', 'Rule', 'Identity', 'Message')
            $script:managedIdentityReviewBlock.rows[0][1] | Should -Be 'ALM-005'
        }
    }

    It 'creates configuration from a template and toggles checker configuration idempotently' {
        $configPath = Join-Path $TestDrive ([guid]::NewGuid().ToString('N') + '.psd1')
        $templatePath = Join-Path $TestDrive 'template.psd1'
        Set-Content $templatePath -Value '@{ assets = @("data") }'
        Set-AlmConfigSolutionCheckEnabledInFile -ConfigPath $configPath -Enabled $true -CreateIfMissing -TemplatePath $templatePath | Should -BeTrue
        (Import-PowerShellDataFile $configPath).solutionCheck.enabled | Should -BeTrue
        Set-AlmConfigSolutionCheckEnabledInFile -ConfigPath $configPath -Enabled $false | Should -BeTrue
        (Import-PowerShellDataFile $configPath).solutionCheck.enabled | Should -BeFalse
        Set-AlmConfigSolutionCheckEnabledInFile -ConfigPath $configPath -Enabled $false | Should -BeFalse
        (Import-PowerShellDataFile $configPath).assets | Should -Be @('data')
    }

    It 'updates solutionCheck.enabled without discarding checker subsettings' {
        $configPath = Join-Path $TestDrive ([guid]::NewGuid().ToString('N') + '.psd1')
        Set-Content $configPath -Value @'
@{
    solutionCheck = @{
        enabled = $false
        geo = 'unitedkingdom'
        failThreshold = 'high'
        ruleSet = '0ad702fe-42e4-4dd1-b2c2-9e3d4a0ef1e6'
    }
}
'@
        Set-AlmConfigSolutionCheckEnabledInFile -ConfigPath $configPath -Enabled $true | Should -BeTrue
        $solutionCheck = (Import-PowerShellDataFile $configPath).solutionCheck
        $solutionCheck.enabled | Should -BeTrue
        $solutionCheck.geo | Should -Be 'unitedkingdom'
        $solutionCheck.failThreshold | Should -Be 'high'
        $solutionCheck.ruleSet | Should -Be '0ad702fe-42e4-4dd1-b2c2-9e3d4a0ef1e6'

        Set-Content $configPath -Value '@{ solutionCheck = @{ geo = "europe" } }'
        Set-AlmConfigSolutionCheckEnabledInFile -ConfigPath $configPath -Enabled $false | Should -BeTrue
        $solutionCheck = (Import-PowerShellDataFile $configPath).solutionCheck
        $solutionCheck.enabled | Should -BeFalse
        $solutionCheck.geo | Should -Be 'europe'
    }

    It 'detects active solution-check settings but ignores commented examples' {
        $commentedConfig = @'
@{
    # solutionCheck = @{
    #     enabled = $true
    # }
    solutions = @(
        @{
            name = 'Example'
            # solutionCheck = @{
            #     enabled = $true
            # }
        }
    )
}
'@
        Get-SolutionCheckEnabledFromConfigContent -ConfigContent $commentedConfig | Should -BeFalse
        Get-SolutionCheckEnabledFromConfigContent -ConfigContent '@{ solutionCheck = @{ enabled = $true } }' | Should -BeTrue
        Get-SolutionCheckEnabledFromConfigContent -ConfigContent '@{ solutions = @(@{ name = "Example"; solutionCheck = @{ enabled = $true } }) }' | Should -BeTrue
        Get-SolutionCheckEnabledFromConfigContent -ConfigContent '@{ solutionCheck = @{ enabled = $false } }' | Should -BeFalse
        { Get-SolutionCheckEnabledFromConfigContent -ConfigContent '@{ solutionCheck = ' } |
            Should -Throw '*Unable to inspect alm-config.psd1*'
    }

    It 'loads explicit checker overrides and combines them with shipped defaults' {
        $configuration = @{
            solutionCheck = @{ enabled = $true; failThreshold = 'High'; maxParallel = 2; customSetting = 'keep' }
        }
        $global = Get-SolutionCheckerExplicitSettings -SolutionCheck $configuration.solutionCheck
        $global.Keys | Should -Be @('enabled', 'failThreshold', 'maxParallel')

        $effective = Get-SolutionCheckerEffectiveSettings -Global $global
        $effective.geo | Should -Be 'Europe'
        $effective.failThreshold | Should -Be 'High'
        $effective.maxParallel | Should -Be 2

        $override = Get-SolutionCheckerExplicitSettings -SolutionCheck @{ failThreshold = 'Low' }
        $merged = Get-SolutionCheckerEffectiveSettings -Global $global -Override $override
        $merged.enabled | Should -BeTrue
        $merged.failThreshold | Should -Be 'Low'
        Get-SolutionCheckerSettingsSummary -Settings $global |
            Should -Be 'Solution checking enabled; threshold: High; max parallel: 2'
        Get-SolutionCheckerSettingsSummary -Settings @{} | Should -Be 'Solution checking disabled'
    }

    It 'writes global checker settings while preserving unknown keys and unrelated configuration' {
        $configPath = Join-Path $TestDrive ([guid]::NewGuid().ToString('N') + '.psd1')
        Set-Content $configPath -Value @'
@{
    assets = @('data')
    solutionCheck = @{
        enabled = $false
        geo = 'unitedkingdom'
        customSetting = 'keep'
    }
    solutions = @(@{ name = 'Core'; mappings = @(@{ source = 'a'; destination = 'b' }) })
}
'@
        $settings = Get-SolutionCheckerEffectiveSettings -Global @{
            enabled           = $true
            geo               = 'UnitedStates'
            failThreshold     = 'High'
            ruleSet           = 'none'
            excludedFiles     = @('CanvasApps/**/*.msapp')
            ruleLevelOverride = @(@{ Id = 'meta-remove-dup-reg'; OverrideLevel = 'Medium' })
            maxParallel       = 6
        }
        Set-AlmConfigSolutionCheckerInFile -ConfigPath $configPath -Settings $settings | Should -BeTrue
        Set-AlmConfigSolutionCheckerInFile -ConfigPath $configPath -Settings $settings | Should -BeFalse

        $saved = Import-PowerShellDataFile $configPath
        $saved.assets | Should -Be @('data')
        $saved.solutionCheck.enabled | Should -BeTrue
        $saved.solutionCheck.geo | Should -Be 'UnitedStates'
        $saved.solutionCheck.failThreshold | Should -Be 'High'
        $saved.solutionCheck.ruleSet | Should -Be 'none'
        $saved.solutionCheck.excludedFiles | Should -Be @('CanvasApps/**/*.msapp')
        $saved.solutionCheck.ruleLevelOverride[0].Id | Should -Be 'meta-remove-dup-reg'
        $saved.solutionCheck.maxParallel | Should -Be 6
        $saved.solutionCheck.customSetting | Should -Be 'keep'
        $saved.solutions[0].mappings[0].destination | Should -Be 'b'
    }

    It 'inserts a missing checker block and replaces a non-hashtable value' {
        $configPath = Join-Path $TestDrive ([guid]::NewGuid().ToString('N') + '.psd1')
        Set-Content $configPath -Value '@{ assets = @("data") }'
        Set-AlmConfigSolutionCheckerInFile -ConfigPath $configPath -Settings @{ enabled = $true } | Should -BeTrue
        (Import-PowerShellDataFile $configPath).solutionCheck.geo | Should -Be 'Europe'

        Set-Content $configPath -Value '@{ solutionCheck = "invalid" }'
        Set-AlmConfigSolutionCheckerInFile -ConfigPath $configPath -Settings @{ enabled = $false; maxParallel = 2 } | Should -BeTrue
        $saved = (Import-PowerShellDataFile $configPath).solutionCheck
        $saved.enabled | Should -BeFalse
        $saved.maxParallel | Should -Be 2
    }

    It 'validates checker thresholds, arrays, rule overrides and concurrency ranges' {
        { Test-SolutionCheckerSettings -Settings @{ failThreshold = 'Severe' } } | Should -Throw '*failThreshold*'
        { Test-SolutionCheckerSettings -Settings @{ maxParallel = 9 } } | Should -Throw '*maxParallel*'
        { Test-SolutionCheckerSettings -Settings @{ maxParallel = '4' } } | Should -Throw '*maxParallel*'
        { Test-SolutionCheckerSettings -Settings @{ enabled = 'yes' } } | Should -Throw '*enabled*'
        { Test-SolutionCheckerSettings -Settings @{ geo = ' ' } } | Should -Throw '*geo*'
        { Test-SolutionCheckerSettings -Settings @{ excludedFiles = @('ok', 3) } } | Should -Throw '*excludedFiles*'
        { Test-SolutionCheckerSettings -Settings @{ ruleLevelOverride = @(@{ Id = 'rule' }) } } | Should -Throw '*OverrideLevel*'
        { Test-SolutionCheckerSettings -Settings @{ ruleLevelOverride = @(@{ OverrideLevel = 'High' }) } } | Should -Throw '*Id*'
        Test-SolutionCheckerSettings -Settings @{ ruleLevelOverride = @{ Id = 'rule'; OverrideLevel = 'Informational' } } | Should -BeTrue
        Test-SolutionCheckerSettings -Settings @{ ruleLevelOverride = 'overrides.json' } | Should -BeTrue
    }

    It 'adds and updates baseline selectors without replacing other validation settings' -ForEach @(
        @{ Initial = '@{}'; HasPreserved = $false }
        @{ Initial = '@{ buildValidation = @{ other = 42 } }'; HasPreserved = $true }
        @{ Initial = '@{ buildValidation = @{ baselineRelease = "old"; other = 42 } }'; HasPreserved = $true }
    ) {
        $configPath = Join-Path $TestDrive ([guid]::NewGuid().ToString('N') + '.psd1')
        Set-Content $configPath -Value $Initial
        Set-AlmConfigBuildValidationBaselineReleaseInFile -ConfigPath $configPath -BaselineRelease "release's name" | Should -BeTrue
        $config = Import-PowerShellDataFile $configPath
        $config.buildValidation.baselineRelease | Should -Be "release's name"
        if ($HasPreserved) { $config.buildValidation.other | Should -Be 42 }
        Set-AlmConfigBuildValidationBaselineReleaseInFile -ConfigPath $configPath -BaselineRelease "release's name" | Should -BeFalse
        Set-AlmConfigBuildValidationBaselineReleaseInFile -ConfigPath $configPath -BaselineRelease '' | Should -BeTrue
    }

    It 'rejects missing, malformed, or non-hashtable configuration before editing' {
        $configPath = Join-Path $TestDrive 'invalid.psd1'
        { Set-AlmConfigBuildValidationBaselineReleaseInFile -ConfigPath $configPath -BaselineRelease '' } | Should -Throw '*not found*'
        Set-Content $configPath -Value '@{'
        { Set-AlmConfigBuildValidationBaselineReleaseInFile -ConfigPath $configPath -BaselineRelease '' } | Should -Throw '*Could not parse*'
        Set-Content $configPath -Value '42'
        { Set-AlmConfigSolutionCheckEnabledInFile -ConfigPath $configPath -Enabled $true } | Should -Throw '*root hashtable*'
        Set-Content $configPath -Value '@{ buildValidation = "not a hashtable" }'
        { Set-AlmConfigBuildValidationBaselineReleaseInFile -ConfigPath $configPath -BaselineRelease '' } | Should -Throw '*must be a hashtable*'
    }

    It 'maps simple and Gitflow strategies and detects the same environment on multiple branches' {
        $dev = [pscustomobject]@{ ShortName = 'DEV'; FriendlyName = 'Development'; Url = 'https://dev.example.com/path' }
        $prod = [pscustomobject]@{ ShortName = 'PROD'; FriendlyName = 'Production'; Url = 'https://prod.example.com/' }
        $simple = @(Get-DefaultBranchEnvironmentMappingsFromStrategy -Strategy Simple -EnvironmentConfigurations @($dev, $prod))
        $simple[0].Environments.Count | Should -Be 2
        $gitflow = @(Get-DefaultBranchEnvironmentMappingsFromStrategy -Strategy GitflowLike -EnvironmentConfigurations @($dev, $prod))
        $gitflow[0].Environments | Should -Be @($dev)
        $gitflow[2].Environments | Should -Be @($prod)
        Test-BranchEnvironmentMappingDuplicate -BranchMappings $gitflow | Should -BeFalse
        Test-BranchEnvironmentMappingDuplicate -BranchMappings @(@{ BranchName = 'main'; Environments = @($dev) }, @{ BranchName = 'develop'; Environments = @($dev) }) | Should -BeTrue
        $noProduction = @(Get-DefaultBranchEnvironmentMappingsFromStrategy -Strategy GitflowLike -EnvironmentConfigurations @($dev))
        $noProduction[2].Environments.Count | Should -Be 0
    }
}

Describe 'Entra ID application management detection' {
    BeforeEach {
        $script:entraDetectedUser = 'user-1'
        $script:entraRoleIds = @()
        $script:entraAllowedToCreateApps = $false
        $script:entraManagedOwners = @()
        $script:entraGraphFailureUri = ''
        $script:entraPermissionDeniedUri = ''
        $script:entraIdApplicationManagementStateCache = @{}
        $script:entraIdApplicationManagementCache = @{}
        Mock Get-AuthToken { [pscustomobject]@{ AccessToken = 'fake-token' } }
        Mock Invoke-RestMethod {
            if (-not [string]::IsNullOrWhiteSpace($script:entraGraphFailureUri) -and $Uri -like $script:entraGraphFailureUri) {
                throw 'Graph permission denied'
            }
            if (-not [string]::IsNullOrWhiteSpace($script:entraPermissionDeniedUri) -and $Uri -like $script:entraPermissionDeniedUri) {
                throw [Microsoft.PowerShell.Commands.HttpResponseException]::new(
                    'Forbidden',
                    [System.Net.Http.HttpResponseMessage]::new([System.Net.HttpStatusCode]::Forbidden))
            }
            switch -Wildcard ($Uri) {
                '*transitiveMemberOf/microsoft.graph.directoryRole*' {
                    return [pscustomobject]@{
                        value = @($script:entraRoleIds | ForEach-Object {
                                [pscustomobject]@{ roleTemplateId = $_; displayName = 'Role' }
                            })
                    }
                }
                '*graph.microsoft.com/v1.0/me?$select=id' {
                    return [pscustomobject]@{ id = $script:entraDetectedUser }
                }
                '*policies/authorizationPolicy*' {
                    return [pscustomobject]@{
                        defaultUserRolePermissions = [pscustomobject]@{ allowedToCreateApps = $script:entraAllowedToCreateApps }
                    }
                }
                '*/owners?*' {
                    return [pscustomobject]@{
                        value = @($script:entraManagedOwners | ForEach-Object { [pscustomobject]@{ id = $_ } })
                    }
                }
                default {
                    return [pscustomobject]@{ value = @() }
                }
            }
        }
        Mock Resolve-EntraIdApplicationByAppId { [pscustomobject]@{ id = 'resolved-object-id' } }
    }

    It 'grants creation from the tenant policy without granting management of every application' {
        $script:entraAllowedToCreateApps = $true
        $state = Get-EntraIdApplicationManagementState -TenantId 'detection.example.invalid'
        $state.CanCreateApplications | Should -BeTrue
        $state.CanManageAllApplications | Should -BeFalse
        $state.CanReadApplications | Should -BeTrue
        $state.UserObjectId | Should -Be 'user-1'
        $state.DirectoryRoles | Should -BeNullOrEmpty
    }

    It 'uses the configured cloud Microsoft Graph host' {
        $savedCloud = $script:SetupCloudConfiguration
        $script:SetupCloudConfiguration = Get-AlmCloudConfiguration -Cloud 'usgov'
        try {
            [void](Get-EntraIdApplicationManagementState -TenantId 'sovereign.example.invalid')

            Should -Invoke Get-AuthToken -Times 1 -Exactly -ParameterFilter {
                $ResourceUrl -eq 'https://graph.microsoft.us'
            }
            Should -Invoke Invoke-RestMethod -Times 1 -Exactly -ParameterFilter {
                $Uri.AbsoluteUri -eq 'https://graph.microsoft.us/v1.0/me?$select=id'
            }
        }
        finally {
            $script:SetupCloudConfiguration = $savedCloud
        }
    }

    It 'marks application search unavailable when the application list is denied' {
        $script:entraPermissionDeniedUri = '*applications?$top=1*'
        $state = Get-EntraIdApplicationManagementState -TenantId 'no-search.example.invalid'
        $state.CanReadApplications | Should -BeFalse
    }

    It 'recognizes Microsoft Graph authorization failures' {
        $forbidden = [Microsoft.PowerShell.Commands.HttpResponseException]::new(
            'Forbidden',
            [System.Net.Http.HttpResponseMessage]::new([System.Net.HttpStatusCode]::Forbidden))
        $serverError = [Microsoft.PowerShell.Commands.HttpResponseException]::new(
            'Server error',
            [System.Net.Http.HttpResponseMessage]::new([System.Net.HttpStatusCode]::InternalServerError))
        Test-EntraIdPermissionDenied -ErrorRecord ([System.Management.Automation.ErrorRecord]::new(
                $forbidden, 'Forbidden', [System.Management.Automation.ErrorCategory]::PermissionDenied, $null)) |
            Should -BeTrue
        Test-EntraIdPermissionDenied -ErrorRecord ([System.Management.Automation.ErrorRecord]::new(
                $serverError, 'ServerError', [System.Management.Automation.ErrorCategory]::NotSpecified, $null)) |
            Should -BeFalse
    }

    It 'grants create and manage-all access for the <RoleName> role' -ForEach @(
        @{ RoleName = 'Global Administrator'; RoleId = '62e90394-69f5-4237-9190-012177145e10'; ManagesAll = $true }
        @{ RoleName = 'Application Administrator'; RoleId = '9b895d92-2cd3-44c7-9d02-a6ac2d5ea5c3'; ManagesAll = $true }
        @{ RoleName = 'Cloud Application Administrator'; RoleId = '158c047a-c907-4556-b7ef-446551a6b5f7'; ManagesAll = $true }
        @{ RoleName = 'Application Developer'; RoleId = 'cf1c38e5-3621-4004-a7cb-879624dced7c'; ManagesAll = $false }
    ) {
        $script:entraRoleIds = @($RoleId)
        $script:entraAllowedToCreateApps = $false
        $state = Get-EntraIdApplicationManagementState -TenantId "detection-$RoleId.example.invalid"
        $state.CanCreateApplications | Should -BeTrue
        $state.CanManageAllApplications | Should -Be $ManagesAll
        $state.DirectoryRoles | Should -Contain $RoleName
    }

    It 'denies creation when the policy disallows it and no role grants it' {
        $state = Get-EntraIdApplicationManagementState -TenantId 'denied.example.invalid'
        $state.CanCreateApplications | Should -BeFalse
        $state.CanManageAllApplications | Should -BeFalse
    }

    It 'keeps capabilities unknown for unrecognized or custom directory roles' {
        $script:entraRoleIds = @('11111111-1111-1111-1111-111111111111')
        $script:entraAllowedToCreateApps = $false
        $state = Get-EntraIdApplicationManagementState -TenantId 'custom-role.example.invalid'
        $state.CanCreateApplications | Should -BeNullOrEmpty
        $state.CanManageAllApplications | Should -BeNullOrEmpty
    }

    It 'keeps capabilities unknown when the role and policy reads fail' {
        $script:entraGraphFailureUri = '*graph.microsoft.com*'
        $state = Get-EntraIdApplicationManagementState -TenantId 'unavailable.example.invalid'
        $state.CanCreateApplications | Should -BeNullOrEmpty
        $state.CanManageAllApplications | Should -BeNullOrEmpty
    }

    It 'does not deny creation from policy alone when directory roles are unavailable' {
        $script:entraGraphFailureUri = '*transitiveMemberOf/microsoft.graph.directoryRole*'
        $state = Get-EntraIdApplicationManagementState -TenantId 'roles-unavailable.example.invalid'
        $state.CanCreateApplications | Should -BeNullOrEmpty
        $state.CanManageAllApplications | Should -BeNullOrEmpty
    }

    It 'keeps create access unknown when only the tenant policy is unavailable' {
        $script:entraGraphFailureUri = '*policies/authorizationPolicy*'
        $state = Get-EntraIdApplicationManagementState -TenantId 'policy-unavailable.example.invalid'
        $state.CanCreateApplications | Should -BeNullOrEmpty
        $state.CanManageAllApplications | Should -BeFalse
    }

    It 'reuses one tenant detection result until Force is requested' {
        $script:entraAllowedToCreateApps = $true
        [void](Get-EntraIdApplicationManagementState -TenantId 'cached.example.invalid')
        [void](Get-EntraIdApplicationManagementState -TenantId 'cached.example.invalid')
        Should -Invoke Invoke-RestMethod -Times 4 -Exactly
        [void](Get-EntraIdApplicationManagementState -TenantId 'cached.example.invalid' -Force)
        Should -Invoke Invoke-RestMethod -Times 8 -Exactly
    }

    It 'treats the signed-in user as a permitted owner of the application' {
        $script:entraManagedOwners = @('user-1', 'user-2')
        $state = Get-EntraIdApplicationManagementState -TenantId 'owner.example.invalid'
        Test-EntraIdApplicationManagement `
            -TenantId 'owner.example.invalid' `
            -ApplicationObjectId 'application-object' `
            -State $state | Should -BeTrue
    }

    It 'denies a user who is not an owner and has no managing role' {
        $script:entraManagedOwners = @('someone-else')
        $state = Get-EntraIdApplicationManagementState -TenantId 'nonowner.example.invalid'
        Test-EntraIdApplicationManagement `
            -TenantId 'nonowner.example.invalid' `
            -ApplicationObjectId 'application-object' `
            -State $state | Should -BeFalse
    }

    It 'keeps access unknown when the role list is unavailable and the user is not an owner' {
        $script:entraGraphFailureUri = '*transitiveMemberOf/microsoft.graph.directoryRole*'
        $script:entraManagedOwners = @('someone-else')
        $state = Get-EntraIdApplicationManagementState -TenantId 'role-unknown.example.invalid'
        $state.CanManageAllApplications | Should -BeNullOrEmpty
        Test-EntraIdApplicationManagement `
            -TenantId 'role-unknown.example.invalid' `
            -ApplicationObjectId 'application-object' `
            -State $state | Should -BeNullOrEmpty
    }

    It 'allows a managing role without reading application owners' {
        $script:entraRoleIds = @('9b895d92-2cd3-44c7-9d02-a6ac2d5ea5c3')
        $state = Get-EntraIdApplicationManagementState -TenantId 'admin.example.invalid'
        Test-EntraIdApplicationManagement `
            -TenantId 'admin.example.invalid' `
            -ApplicationObjectId 'application-object' `
            -State $state | Should -BeTrue
        Should -Invoke Invoke-RestMethod -Times 0 -Exactly -ParameterFilter { $Uri -like '*/owners?*' }
    }

    It 'resolves the application object ID from the client ID' {
        $script:entraManagedOwners = @('user-1')
        $state = Get-EntraIdApplicationManagementState -TenantId 'resolve.example.invalid'
        Test-EntraIdApplicationManagement `
            -TenantId 'resolve.example.invalid' `
            -ApplicationId 'application-client' `
            -State $state | Should -BeTrue
        Should -Invoke Resolve-EntraIdApplicationByAppId -Times 1 -Exactly -ParameterFilter {
            $ApplicationId -eq 'application-client' -and $TenantId -eq 'resolve.example.invalid'
        }
        Should -Invoke Invoke-RestMethod -Times 1 -Exactly -ParameterFilter {
            $Uri -like '*/applications/resolved-object-id/owners?*'
        }
    }

    It 're-detects when a supplied state belongs to another tenant' {
        $script:entraManagedOwners = @('user-1')
        $state = Get-EntraIdApplicationManagementState -TenantId 'state-tenant.example.invalid'
        Test-EntraIdApplicationManagement `
            -TenantId 'other-tenant.example.invalid' `
            -ApplicationObjectId 'application-object' `
            -State $state | Should -BeTrue
        Should -Invoke Invoke-RestMethod -Times 2 -Exactly -ParameterFilter { $Uri -like '*policies/authorizationPolicy*' }
    }

    It 'keeps application access unknown when the user identity or owner list is unavailable' {
        $state = Get-EntraIdApplicationManagementState -TenantId 'unknown.example.invalid'
        Test-EntraIdApplicationManagement `
            -TenantId 'unknown.example.invalid' `
            -ApplicationObjectId 'application-object' `
            -State ([pscustomobject]@{ UserObjectId = $null; CanManageAllApplications = $false }) |
            Should -BeNullOrEmpty

        $script:entraManagedOwners = @('user-1')
        $script:entraGraphFailureUri = '*/owners?*'
        Test-EntraIdApplicationManagement `
            -TenantId 'unknown.example.invalid' `
            -ApplicationObjectId 'application-object-2' `
            -State $state | Should -BeNullOrEmpty
    }

    It 'returns unknown capabilities for a blank tenant' {
        $state = Get-EntraIdApplicationManagementState -TenantId ''
        $state.TenantId | Should -Be ''
        $state.CanCreateApplications | Should -BeNullOrEmpty
        $state.CanManageAllApplications | Should -BeNullOrEmpty
        Test-EntraIdApplicationManagement -TenantId '' -ApplicationObjectId 'application-object' | Should -BeNullOrEmpty
    }
}

Describe 'Entra ID application validation and search' {
    BeforeAll {
        function Get-EntraValidationFixture {
            param(
                [string[]]$AllowedAuthTypes = @('Secret', 'WIF'),
                [string[]]$Issues = @(),
                [bool]$HasUsableFederatedCredential = $true,
                [bool]$IsReady = $true,
                [bool]$CheckFailed = $false,
                [bool]$PermissionDenied = $false,
                [string]$CheckError = ''
            )
            [pscustomobject]@{
                ApplicationId                = 'app-id'
                ApplicationObjectId          = 'object-id'
                DisplayName                  = 'Test App'
                Exists                       = $true
                HasServicePrincipal          = $true
                HasClientSecret              = $true
                HasUsableClientSecret        = $true
                HasFederatedCredential       = $true
                HasUsableFederatedCredential = $HasUsableFederatedCredential
                AllowedAuthTypes             = @($AllowedAuthTypes)
                Issues                       = @($Issues)
                IsReady                      = $IsReady
                CheckFailed                  = $CheckFailed
                PermissionDenied             = $PermissionDenied
                CheckError                   = $CheckError
            }
        }
    }

    BeforeEach {
        $script:validationApplication = $null
        $script:validationFederated = @()
        $script:validationServicePrincipals = @([pscustomobject]@{ id = 'sp-id'; appId = 'app-id' })
        $script:validationAppReadError = $false
        $script:validationAppReadForbidden = $false
        $script:validationFederatedReadError = $false
        $script:validationSearchResponse = @()
        $script:validationSearchPermissionDenied = $false
        $script:validationSearchError = $false
        $script:validationFutureSecret = [pscustomobject]@{
            displayName   = 'current'
            startDateTime = [datetimeoffset]::UtcNow.AddDays(-1).ToString('o')
            endDateTime   = [datetimeoffset]::UtcNow.AddYears(1).ToString('o')
        }
        $script:validationExpiredSecret = [pscustomobject]@{
            displayName = 'expired'
            endDateTime = [datetimeoffset]::UtcNow.AddDays(-1).ToString('o')
        }
        $script:validationWifCredential = [pscustomobject]@{
            id        = 'federated-id'
            name      = 'github'
            issuer    = 'https://token.actions.githubusercontent.com'
            subject   = 'repo:example/repository:environment:TEST'
            audiences = @('api://AzureADTokenExchange')
        }
        $script:validationApplication = [pscustomobject]@{
            id                    = 'object-id'
            appId                 = 'app-id'
            displayName           = 'Test App'
            passwordCredentials   = @($script:validationFutureSecret)
            requiredResourceAccess = @(
                [pscustomobject]@{
                    resourceAppId  = '00000007-0000-0000-c000-000000000000'
                    resourceAccess = @(
                        [pscustomobject]@{
                            id   = '78ce3f0f-a1ce-49c2-8cde-64b5c0896db4'
                            type = 'Scope'
                        }
                    )
                }
            )
        }
        $script:validationFederated = @($script:validationWifCredential)

        Mock Get-AuthToken { [pscustomobject]@{ AccessToken = 'fake-token' } }
        Mock Write-Warning {}
        Mock Invoke-RestMethod {
            if ($Uri -like '*passwordCredentials*') {
                if ($script:validationAppReadForbidden) {
                    throw [Microsoft.PowerShell.Commands.HttpResponseException]::new(
                        'Forbidden',
                        [System.Net.Http.HttpResponseMessage]::new([System.Net.HttpStatusCode]::Forbidden))
                }
                if ($script:validationAppReadError) { throw 'Application read denied' }
                return [pscustomobject]@{ value = @($script:validationApplication) }
            }
            if ($Uri -like '*servicePrincipals?*') {
                return [pscustomobject]@{ value = @($script:validationServicePrincipals) }
            }
            if ($Uri -like '*federatedIdentityCredentials*') {
                if ($script:validationFederatedReadError) { throw 'Federated read denied' }
                return [pscustomobject]@{ value = @($script:validationFederated) }
            }
            if ($Uri -like '*startswith(displayName*') {
                if ($script:validationSearchPermissionDenied) {
                    throw [Microsoft.PowerShell.Commands.HttpResponseException]::new(
                        'Forbidden',
                        [System.Net.Http.HttpResponseMessage]::new([System.Net.HttpStatusCode]::Forbidden))
                }
                if ($script:validationSearchError) { throw 'Search failed' }
                return [pscustomobject]@{ value = @($script:validationSearchResponse) }
            }
            return [pscustomobject]@{ value = @() }
        }
        Mock Select-FromMenu { 0 }
        Mock Read-TextWithDefault { 'display-fragment' }
        Mock Read-SecretText { 'fake-secret-value' }
        Mock Read-YesNo { $true }
    }

    It 'validates a ready application with both authentication methods' {
        $result = Test-EntraIdApplicationRegistration -ApplicationId 'app-id' -TenantId 'validation.example.invalid'
        $result.IsReady | Should -BeTrue
        $result.Exists | Should -BeTrue
        $result.HasServicePrincipal | Should -BeTrue
        $result.HasDataversePermission | Should -BeTrue
        $result.HasUsableClientSecret | Should -BeTrue
        $result.HasUsableFederatedCredential | Should -BeTrue
        $result.AllowedAuthTypes | Should -Be @('Secret', 'WIF')
        $result.Issues.Count | Should -Be 0
        $result.CheckFailed | Should -BeFalse
    }

    It 'reports the authentication methods configured on the application' -ForEach @(
        @{ Secret = $true; Wif = $true; Expected = @('Secret', 'WIF') }
        @{ Secret = $true; Wif = $false; Expected = @('Secret') }
        @{ Secret = $false; Wif = $true; Expected = @('WIF') }
    ) {
        $script:validationApplication.passwordCredentials = @()
        $script:validationFederated = @()
        if ($Secret) { $script:validationApplication.passwordCredentials = @($script:validationFutureSecret) }
        if ($Wif) { $script:validationFederated = @($script:validationWifCredential) }
        $result = Test-EntraIdApplicationRegistration -ApplicationId 'app-id' -TenantId 'validation.example.invalid'
        $result.AllowedAuthTypes | Should -Be $Expected
    }

    It 'reports an application with no usable credentials' {
        $script:validationApplication.passwordCredentials = @()
        $script:validationFederated = @()
        $result = Test-EntraIdApplicationRegistration -ApplicationId 'app-id' -TenantId 'validation.example.invalid'
        $result.AllowedAuthTypes.Count | Should -Be 0
        $result.IsReady | Should -BeFalse
        ($result.Issues -join ' ') | Should -Match 'no usable client secret or federated identity credential'
    }

    It 'reports a missing Dataverse user_impersonation permission' {
        $script:validationApplication.requiredResourceAccess = @()
        $result = Test-EntraIdApplicationRegistration -ApplicationId 'app-id' -TenantId 'validation.example.invalid'
        $result.HasDataversePermission | Should -BeFalse
        $result.IsReady | Should -BeFalse
        ($result.Issues -join ' ') | Should -Match 'missing the Dataverse user_impersonation permission'
    }

    It 'reports client secrets that are not valid yet' {
        $script:validationApplication.passwordCredentials = @(
            [pscustomobject]@{
                displayName   = 'future'
                startDateTime = [datetimeoffset]::UtcNow.AddDays(1).ToString('o')
                endDateTime   = [datetimeoffset]::UtcNow.AddYears(1).ToString('o')
            }
        )
        $script:validationFederated = @()
        $result = Test-EntraIdApplicationRegistration -ApplicationId 'app-id' -TenantId 'validation.example.invalid'
        $result.HasClientSecret | Should -BeTrue
        $result.HasUsableClientSecret | Should -BeFalse
        $result.AllowedAuthTypes.Count | Should -Be 0
        ($result.Issues -join ' ') | Should -Match 'not valid yet'
    }

    It 'reports expired client secrets' {
        $script:validationApplication.passwordCredentials = @($script:validationExpiredSecret)
        $script:validationFederated = @()
        $result = Test-EntraIdApplicationRegistration -ApplicationId 'app-id' -TenantId 'validation.example.invalid'
        $result.HasClientSecret | Should -BeTrue
        $result.HasUsableClientSecret | Should -BeFalse
        $result.AllowedAuthTypes.Count | Should -Be 0
        ($result.Issues -join ' ') | Should -Match 'have expired'
    }

    It 'reports missing enterprise applications and unusable federated credentials' {
        $script:validationServicePrincipals = @()
        $script:validationFederated = @([pscustomobject]@{
                id        = 'wrong-audience'
                audiences = @('api://OtherApi')
            })
        $result = Test-EntraIdApplicationRegistration -ApplicationId 'app-id' -TenantId 'validation.example.invalid'
        $result.HasServicePrincipal | Should -BeFalse
        $result.HasUsableFederatedCredential | Should -BeFalse
        ($result.Issues -join ' ') | Should -Match 'no enterprise application'
        ($result.Issues -join ' ') | Should -Match 'none use api://AzureADTokenExchange audience'
    }

    It 'accepts only the provider-specific federated credential issuer' -ForEach @(
        @{ Provider = 'GitHub'; Issuer = 'https://token.actions.githubusercontent.com'; Expected = $true }
        @{ Provider = 'GitHub'; Issuer = 'https://vstoken.dev.azure.com/example'; Expected = $false }
        @{ Provider = 'AzureDevOps'; Issuer = 'https://vstoken.dev.azure.com/example'; Expected = $true }
        @{ Provider = 'AzureDevOps'; Issuer = 'https://token.actions.githubusercontent.com'; Expected = $false }
    ) {
        $script:validationFederated = @([pscustomobject]@{
                id        = 'federated-id'
                issuer    = $Issuer
                audiences = @('api://AzureADTokenExchange')
            })
        $result = Test-EntraIdApplicationRegistration `
            -ApplicationId 'app-id' `
            -TenantId 'validation.example.invalid' `
            -ProviderName $Provider
        $result.HasUsableFederatedCredential | Should -Be $Expected
    }

    It 'requires the exact federated credential issuer when one is supplied' {
        $script:validationFederated = @(
            [pscustomobject]@{
                id        = 'federated-id'
                issuer    = 'https://vstoken.dev.azure.com/other'
                subject   = 'sc://example-organization/Example project/TEST'
                audiences = @('api://AzureADTokenExchange')
            }
        )
        $wrong = Test-EntraIdApplicationRegistration `
            -ApplicationId 'app-id' `
            -TenantId 'validation.example.invalid' `
            -ProviderName 'AzureDevOps' `
            -ExpectedFederatedIssuer 'https://vstoken.dev.azure.com/expected'
        $wrong.HasUsableFederatedCredential | Should -BeFalse
        ($wrong.Issues -join ' ') | Should -Match 'none use the Azure DevOps issuer'

        $matching = Test-EntraIdApplicationRegistration `
            -ApplicationId 'app-id' `
            -TenantId 'validation.example.invalid' `
            -ProviderName 'AzureDevOps' `
            -ExpectedFederatedIssuer 'https://vstoken.dev.azure.com/other'
        $matching.HasUsableFederatedCredential | Should -BeTrue
    }

    It 'requires the exact federated credential subject when one is supplied' {
        $matching = Test-EntraIdApplicationRegistration `
            -ApplicationId 'app-id' `
            -TenantId 'validation.example.invalid' `
            -ProviderName 'GitHub' `
            -ExpectedFederatedSubject 'repo:example/repository:environment:TEST'
        $matching.HasUsableFederatedCredential | Should -BeTrue
        $matching.IsReady | Should -BeTrue

        $wrong = Test-EntraIdApplicationRegistration `
            -ApplicationId 'app-id' `
            -TenantId 'validation.example.invalid' `
            -ProviderName 'GitHub' `
            -ExpectedFederatedSubject 'repo:example/repository:environment:PROD'
        $wrong.HasUsableFederatedCredential | Should -BeFalse
        $wrong.IsReady | Should -BeFalse
        ($wrong.Issues -join ' ') | Should -Match 'not the required subject'
        ($wrong.Issues -join ' ') | Should -Match ([regex]::Escape('repo:example/repository:environment:PROD'))
    }

    It 'reports a missing application as not existing' {
        $script:validationApplication = $null
        $result = Test-EntraIdApplicationRegistration -ApplicationId 'missing-app' -TenantId 'validation.example.invalid'
        $result.Exists | Should -BeFalse
        $result.IsReady | Should -BeFalse
        ($result.Issues -join ' ') | Should -Match 'No application with client ID'
    }

    It 'returns a check failure when the application cannot be read' {
        $script:validationAppReadError = $true
        $result = Test-EntraIdApplicationRegistration -ApplicationId 'app-id' -TenantId 'validation.example.invalid'
        $result.CheckFailed | Should -BeTrue
        $result.PermissionDenied | Should -BeFalse
        $result.CheckError | Should -Match 'Could not read the application'
        $result.AllowedAuthTypes.Count | Should -Be 0
    }

    It 'classifies a forbidden application read as a permission denial' {
        $script:validationAppReadForbidden = $true
        $result = Test-EntraIdApplicationRegistration -ApplicationId 'app-id' -TenantId 'validation.example.invalid'
        $result.CheckFailed | Should -BeTrue
        $result.PermissionDenied | Should -BeTrue
        $result.CheckError | Should -Match 'Could not read the application'
    }

    It 'keeps WIF available when federated credentials cannot be read' {
        $script:validationFederatedReadError = $true
        $result = Test-EntraIdApplicationRegistration -ApplicationId 'app-id' -TenantId 'validation.example.invalid'
        $result.CheckFailed | Should -BeTrue
        $result.CheckError | Should -Match 'Could not read federated identity credentials'
        $result.HasUsableFederatedCredential | Should -BeNullOrEmpty
        $result.AllowedAuthTypes | Should -Contain 'WIF'
        $result.AllowedAuthTypes | Should -Contain 'Secret'
    }

    It 'fails validation when the application ID or tenant is blank' {
        $result = Test-EntraIdApplicationRegistration -ApplicationId '' -TenantId ''
        $result.CheckFailed | Should -BeTrue
        $result.CheckError | Should -Match 'client ID and tenant are required'
    }

    It 'searches applications by display-name prefix and sorts the matches' {
        $script:validationSearchResponse = @(
            [pscustomobject]@{ displayName = 'Zulu'; appId = '2' }
            [pscustomobject]@{ displayName = 'Alpha'; appId = '1' }
        )
        $result = Find-EntraIdApplicationByDisplayName -TenantId 'search.example.invalid' -NameFragment 'a'
        @($result.Applications).Count | Should -Be 2
        $result.Applications[0].displayName | Should -Be 'Alpha'
        $result.Applications[1].displayName | Should -Be 'Zulu'
        $result.PermissionDenied | Should -BeFalse
        $result.Error | Should -BeNullOrEmpty
    }

    It 'distinguishes search permission denial from other search failures' {
        $script:validationSearchPermissionDenied = $true
        $denied = Find-EntraIdApplicationByDisplayName -TenantId 'search.example.invalid' -NameFragment 'a'
        $denied.PermissionDenied | Should -BeTrue
        $denied.Applications.Count | Should -Be 0

        $script:validationSearchPermissionDenied = $false
        $script:validationSearchError = $true
        $failed = Find-EntraIdApplicationByDisplayName -TenantId 'search.example.invalid' -NameFragment 'a'
        $failed.PermissionDenied | Should -BeFalse
        $failed.Error | Should -Match 'Application search failed'
    }

    It 'returns no search results for blank input' {
        $result = Find-EntraIdApplicationByDisplayName -TenantId 'search.example.invalid' -NameFragment ''
        $result.Applications.Count | Should -Be 0
        $result.PermissionDenied | Should -BeFalse
        $result.Error | Should -BeNullOrEmpty
    }

    It 'selects a searched application from the result menu' {
        Mock Find-EntraIdApplicationByDisplayName {
            [pscustomobject]@{
                Applications     = @([pscustomobject]@{ displayName = 'App One'; appId = 'app-one' })
                PermissionDenied = $false
                Error            = $null
            }
        }
        Mock Select-FromMenu { 0 }
        $result = Select-EntraIdApplicationBySearch -TenantId 'search.example.invalid'
        $result.appId | Should -Be 'app-one'
    }

    It 'returns null when search is cancelled or denied' {
        Mock Find-EntraIdApplicationByDisplayName {
            [pscustomobject]@{
                Applications     = @([pscustomobject]@{ displayName = 'App One'; appId = 'app-one' })
                PermissionDenied = $false
                Error            = $null
            }
        }
        Mock Select-FromMenu { 2 }
        Select-EntraIdApplicationBySearch -TenantId 'search.example.invalid' | Should -BeNullOrEmpty

        Mock Find-EntraIdApplicationByDisplayName {
            [pscustomobject]@{ Applications = @(); PermissionDenied = $true; Error = $null }
        }
        Select-EntraIdApplicationBySearch -TenantId 'search.example.invalid' | Should -BeNullOrEmpty
        Should -Invoke Write-Warning -Times 1 -Exactly
    }

    It 'offers to search again when no application matched' {
        $script:searchAttempt = 0
        Mock Find-EntraIdApplicationByDisplayName {
            $script:searchAttempt++
            if ($script:searchAttempt -eq 1) {
                return [pscustomobject]@{ Applications = @(); PermissionDenied = $false; Error = $null }
            }
            return [pscustomobject]@{
                Applications     = @([pscustomobject]@{ displayName = 'App One'; appId = 'app-one' })
                PermissionDenied = $false
                Error            = $null
            }
        }
        $script:searchMenuAnswers = [System.Collections.Generic.Queue[int]]::new()
        $script:searchMenuAnswers.Enqueue(0) # Search again
        $script:searchMenuAnswers.Enqueue(0) # Select the result
        Mock Select-FromMenu { $script:searchMenuAnswers.Dequeue() }
        $result = Select-EntraIdApplicationBySearch -TenantId 'search.example.invalid'
        $result.appId | Should -Be 'app-one'
        Should -Invoke Find-EntraIdApplicationByDisplayName -Times 2 -Exactly
    }

    It 'returns a validated credential for the selected authentication method' -ForEach @(
        @{ Provider = 'GitHub'; WifIndex = 0; SecretIndex = 1 }
        @{ Provider = 'AzureDevOps'; WifIndex = 1; SecretIndex = 0 }
    ) {
        Mock Test-EntraIdApplicationRegistration { Get-EntraValidationFixture }
        Mock Select-FromMenu { $WifIndex }
        $wifCredential = Read-SetupEntraIdApplicationCredential -TenantId 'validation.example.invalid' -ProviderName $Provider -ApplicationId 'app-id'
        $wifCredential.AuthType | Should -Be 'WIF'
        $wifCredential.ClientSecret | Should -BeNullOrEmpty
        $wifCredential.Name | Should -Be 'Test App'
        $wifCredential.ApplicationObjectId | Should -Be 'object-id'
        Should -Invoke Read-SecretText -Times 0 -Exactly

        Mock Select-FromMenu { $SecretIndex }
        $secretCredential = Read-SetupEntraIdApplicationCredential -TenantId 'validation.example.invalid' -ProviderName $Provider -ApplicationId 'app-id'
        $secretCredential.AuthType | Should -Be 'Secret'
        $secretCredential.ClientSecret | Should -Be 'fake-secret-value'
        Should -Invoke Read-SecretText -Times 1 -Exactly
    }

    It 'auto-selects the only configured authentication method' -ForEach @(
        @{ Allowed = @('Secret'); Expected = 'Secret'; SecretPrompts = 1 }
        @{ Allowed = @('WIF'); Expected = 'WIF'; SecretPrompts = 0 }
    ) {
        Mock Test-EntraIdApplicationRegistration { Get-EntraValidationFixture -AllowedAuthTypes $Allowed }
        $result = Read-SetupEntraIdApplicationCredential -TenantId 'validation.example.invalid' -ProviderName 'GitHub' -ApplicationId 'app-id'
        $result.AuthType | Should -Be $Expected
        Should -Invoke Select-FromMenu -Times 0 -Exactly
        Should -Invoke Read-SecretText -Times $SecretPrompts -Exactly
    }

    It 'shows validation details and continues when the user accepts the problems' {
        Mock Test-EntraIdApplicationRegistration {
            Get-EntraValidationFixture -AllowedAuthTypes @('WIF') -Issues @('Application has no usable credential.') -IsReady $false
        }
        Mock Select-FromMenu { 0 }
        $result = Read-SetupEntraIdApplicationCredential -TenantId 'validation.example.invalid' -ProviderName 'GitHub' -ApplicationId 'app-id'
        $result.AuthType | Should -Be 'WIF'
        Should -Invoke Select-FromMenu -Times 1 -Exactly -ParameterFilter {
            $Title -like '*needs attention*' -and ($PromptGuidanceLines -contains 'Application has no usable credential.')
        }
    }

    It 'rechecks the same application until it is valid' {
        $script:validationAttempt = 0
        Mock Test-EntraIdApplicationRegistration {
            $script:validationAttempt++
            if ($script:validationAttempt -eq 1) {
                return Get-EntraValidationFixture -AllowedAuthTypes @('WIF') -Issues @('Application has no usable credential.') -IsReady $false
            }
            return Get-EntraValidationFixture -AllowedAuthTypes @('WIF')
        }
        Mock Select-FromMenu { 1 }
        $result = Read-SetupEntraIdApplicationCredential -TenantId 'validation.example.invalid' -ProviderName 'GitHub' -ApplicationId 'app-id'
        $result.AuthType | Should -Be 'WIF'
        Should -Invoke Test-EntraIdApplicationRegistration -Times 2 -Exactly
    }

    It 'prompts for a different application ID when the user declines the current one' {
        $script:validationAttempt = 0
        Mock Test-EntraIdApplicationRegistration {
            $script:validationAttempt++
            if ($script:validationAttempt -eq 1) {
                return Get-EntraValidationFixture -AllowedAuthTypes @('WIF') -Issues @('Application has no usable credential.') -IsReady $false
            }
            return Get-EntraValidationFixture -AllowedAuthTypes @('WIF')
        }
        Mock Select-FromMenu { 2 }
        $script:applicationIdAnswers = [System.Collections.Generic.Queue[string]]::new()
        $script:applicationIdAnswers.Enqueue('00000000-0000-0000-0000-000000000001')
        $script:applicationIdAnswers.Enqueue('00000000-0000-0000-0000-000000000003')
        Mock Read-TextWithDefault { $script:applicationIdAnswers.Dequeue() }
        $result = Read-SetupEntraIdApplicationCredential -TenantId 'validation.example.invalid' -ProviderName 'GitHub'
        $result.ApplicationId | Should -Be '00000000-0000-0000-0000-000000000003'
        Should -Invoke Test-EntraIdApplicationRegistration -Times 2 -Exactly
        Should -Invoke Test-EntraIdApplicationRegistration -Times 1 -Exactly -ParameterFilter {
            $ApplicationId -eq '00000000-0000-0000-0000-000000000003'
        }
    }

    It 'shows creation guidance when prompting for a manually created application' {
        Mock Test-EntraIdApplicationRegistration { Get-EntraValidationFixture -AllowedAuthTypes @('WIF') }
        Mock Read-TextWithDefault { '00000000-0000-0000-0000-000000000001' }
        $result = Read-SetupEntraIdApplicationCredential `
            -TenantId 'validation.example.invalid' `
            -ProviderName 'GitHub' `
            -ShowCreationInstructions
        $result.AuthType | Should -Be 'WIF'
        Should -Invoke Read-TextWithDefault -Times 1 -Exactly -ParameterFilter {
            ($PromptGuidanceLines -join ' ') -match 'Entra admin center'
        }
    }

    It 'removes WIF when extension mode does not support it' {
        Mock Test-EntraIdApplicationRegistration { Get-EntraValidationFixture }
        $result = Read-SetupEntraIdApplicationCredential `
            -TenantId 'validation.example.invalid' `
            -ProviderName 'AzureDevOps' `
            -ApplicationId 'app-id' `
            -DisableWorkloadIdentityFederation
        $result.AuthType | Should -Be 'Secret'
        Should -Invoke Select-FromMenu -Times 0 -Exactly
        Should -Invoke Read-SecretText -Times 1 -Exactly
    }

    It 'keeps both methods available after a validation check failure is continued' {
        Mock Test-EntraIdApplicationRegistration {
            Get-EntraValidationFixture -AllowedAuthTypes @() -CheckFailed $true -CheckError 'Graph unavailable' -IsReady $false
        }
        $script:menuAnswers = [System.Collections.Generic.Queue[int]]::new()
        $script:menuAnswers.Enqueue(0) # Continue
        $script:menuAnswers.Enqueue(0) # GitHub WIF
        Mock Select-FromMenu { $script:menuAnswers.Dequeue() }
        $result = Read-SetupEntraIdApplicationCredential -TenantId 'validation.example.invalid' -ProviderName 'GitHub' -ApplicationId 'app-id'
        $result.AuthType | Should -Be 'WIF'
        Should -Invoke Select-FromMenu -Times 2 -Exactly
        Should -Invoke Select-FromMenu -Times 1 -Exactly -ParameterFilter {
            ($PromptGuidanceLines -join ' ') -match 'Graph unavailable' -and
            ($PromptGuidanceLines -join ' ') -match 'temporary Microsoft Graph or connectivity issue' -and
            ($PromptGuidanceLines -join ' ') -notmatch 'permission to read'
        }
    }

    It 'offers a return to credential selection when application checks cannot complete' {
        Mock Test-EntraIdApplicationRegistration {
            $validation = Get-EntraValidationFixture `
                -AllowedAuthTypes @() `
                -CheckFailed $true `
                -PermissionDenied $true `
                -CheckError '403 Forbidden' `
                -IsReady $false
            $validation.HasServicePrincipal = $null
            return $validation
        }
        Mock Select-FromMenu { 3 }
        Mock Write-Warning {}

        $result = Read-SetupEntraIdApplicationCredential `
            -TenantId 'validation.example.invalid' `
            -ProviderName 'AzureDevOps' `
            -ApplicationId 'app-id'

        $result.BackRequested | Should -BeTrue
        Should -Invoke Select-FromMenu -Times 1 -Exactly -ParameterFilter {
            $Items -contains 'Go back to credential selection' -and
            ($PromptGuidanceLines -join ' ') -match '403 Forbidden' -and
            ($PromptGuidanceLines -join ' ') -match 'Access to one or more Entra application details was denied'
        }
        Should -Invoke Read-SecretText -Times 0 -Exactly
    }

    It 'dims WIF when continuing an app without a usable WIF credential and management is denied' {
        Mock Test-EntraIdApplicationRegistration {
            Get-EntraValidationFixture `
                -AllowedAuthTypes @() `
                -HasUsableFederatedCredential $false `
                -Issues @('Application has no usable credential.') `
                -IsReady $false
        }
        Mock Test-EntraIdApplicationManagement { $false }
        $script:menuAnswers = [System.Collections.Generic.Queue[int]]::new()
        $script:menuAnswers.Enqueue(0) # Continue
        $script:menuAnswers.Enqueue(1) # GitHub client secret
        Mock Select-FromMenu { $script:menuAnswers.Dequeue() }
        $result = Read-SetupEntraIdApplicationCredential `
            -TenantId 'validation.example.invalid' `
            -ProviderName 'GitHub' `
            -ApplicationId 'app-id'
        $result.AuthType | Should -Be 'Secret'
        Should -Invoke Select-FromMenu -Times 1 -Exactly -ParameterFilter {
            $Title -eq 'Select authentication type' -and
            ($DimItems -join ' ') -match 'requires Entra ID permissions'
        }
    }

    It 'keeps WIF selectable when management is allowed or unknown' -ForEach @(
        @{ CanManage = $true }
        @{ CanManage = $null }
    ) {
        Mock Test-EntraIdApplicationRegistration {
            Get-EntraValidationFixture `
                -AllowedAuthTypes @() `
                -HasUsableFederatedCredential $false `
                -Issues @('Application has no usable credential.') `
                -IsReady $false
        }
        Mock Test-EntraIdApplicationManagement { $CanManage }
        $script:menuAnswers = [System.Collections.Generic.Queue[int]]::new()
        $script:menuAnswers.Enqueue(0) # Continue
        $script:menuAnswers.Enqueue(0) # GitHub WIF
        Mock Select-FromMenu { $script:menuAnswers.Dequeue() }
        $result = Read-SetupEntraIdApplicationCredential `
            -TenantId 'validation.example.invalid' `
            -ProviderName 'GitHub' `
            -ApplicationId 'app-id'
        $result.AuthType | Should -Be 'WIF'
        Should -Invoke Select-FromMenu -Times 1 -Exactly -ParameterFilter {
            $Title -eq 'Select authentication type' -and @($DimItems).Count -eq 0
        }
    }

    It 'prefers an explicitly supplied friendly name' {
        Mock Test-EntraIdApplicationRegistration { Get-EntraValidationFixture -AllowedAuthTypes @('WIF') }
        $result = Read-SetupEntraIdApplicationCredential `
            -TenantId 'validation.example.invalid' `
            -ProviderName 'GitHub' `
            -ApplicationId 'app-id' `
            -Name 'Custom name'
        $result.Name | Should -Be 'Custom name'
    }

    It 'passes the expected federated issuer and subject to validation' {
        $expectedIssuer = 'https://vstoken.dev.azure.com/example-organization'
        $expectedSubject = 'sc://example-organization/Example project/TEST'
        Mock Test-EntraIdApplicationRegistration { Get-EntraValidationFixture -AllowedAuthTypes @('WIF') }
        [void](Read-SetupEntraIdApplicationCredential `
            -TenantId 'validation.example.invalid' `
            -ProviderName 'AzureDevOps' `
            -ApplicationId 'app-id' `
            -WorkloadIdentityFederationIssuer $expectedIssuer `
            -WorkloadIdentityFederationSubject $expectedSubject)
        Should -Invoke Test-EntraIdApplicationRegistration -Times 1 -Exactly -ParameterFilter {
            $ExpectedFederatedIssuer -eq $expectedIssuer -and
            $ExpectedFederatedSubject -eq $expectedSubject
        }
    }

    It 'warns and re-prompts when a GUID is entered as a secret value' {
        $script:secretAnswers = [System.Collections.Generic.Queue[string]]::new()
        $script:secretAnswers.Enqueue('00000000-0000-0000-0000-000000000001')
        $script:secretAnswers.Enqueue('real-secret-value')
        Mock Read-SecretText { $script:secretAnswers.Dequeue() }
        Mock Read-YesNo { $false }
        Read-SetupEntraIdClientSecret | Should -Be 'real-secret-value'
        Should -Invoke Read-SecretText -Times 2 -Exactly
        Should -Invoke Write-Warning -Times 1 -Exactly
    }

    It 'returns provider-specific manual creation guidance' {
        $githubLines = Get-SetupEntraIdApplicationCreationGuidance -ProviderName 'GitHub'
        $githubText = $githubLines -join ' '
        $githubText | Should -Match 'user_impersonation'
        $githubText | Should -Match 'Grant admin consent'
        $githubText | Should -Match 'workload identity federation is recommended'
        $githubText | Should -Match 'token.actions.githubusercontent.com'
        $githubText | Should -Match 'Federated credentials'
        $githubText | Should -Match 'Other issuer'
        $githubText | Should -Not -Match 'No Dataverse API permission'
        $githubText | Should -Not -Match 'Setup adds'
        $githubText | Should -Not -Match 'for example'
        $githubText | Should -Not -Match 'Power Platform admin center'
        $githubText | Should -Not -Match 'enterprise application'

        $exactSubject = 'repo:example-owner@123456/example-repository@456789:environment:TEST-main'
        $exactLines = Get-SetupEntraIdApplicationCreationGuidance `
            -ProviderName 'GitHub' `
            -WorkloadIdentityFederationSubject $exactSubject
        $exactText = $exactLines -join ' '
        $exactText | Should -Match ([regex]::Escape($exactSubject))
        $exactText | Should -Not -Match 'the exact subject shown by setup'

        $azdoLines = Get-SetupEntraIdApplicationCreationGuidance -ProviderName 'AzureDevOps'
        $azdoText = $azdoLines -join ' '
        $azdoText | Should -Match 'user_impersonation'
        $azdoText | Should -Match 'Grant admin consent'
        $azdoText | Should -Match 'workload identity federation is recommended'
        $azdoText | Should -Match 'service connection'
        $azdoText | Should -Match 'issuer and subject'
        $azdoText | Should -Not -Match 'No Dataverse API permission'
        $azdoText | Should -Not -Match 'Setup adds'
        $azdoText | Should -Not -Match 'Power Platform admin center'
        $azdoText | Should -Not -Match 'enterprise application'
    }
}

Describe 'Setup shared mutation guards' {
    It 'does not create directories under WhatIf but preserves normal creation' {
        $directory = Join-Path $TestDrive 'guarded-directory'
        New-DirectoryIfMissing -Path $directory -WhatIf
        Test-Path $directory | Should -BeFalse
        New-DirectoryIfMissing -Path $directory -Confirm:$false
        Test-Path $directory -PathType Container | Should -BeTrue
    }

    It 'does not create or modify configuration under WhatIf' -ForEach @(
        @{ Setter = 'Set-AlmConfigSolutionsInFile'; Settings = @{ Solutions = @(@{ name = 'Example' }) } }
        @{ Setter = 'Set-AlmConfigSolutionCheckEnabledInFile'; Settings = @{ Enabled = $true } }
        @{ Setter = 'Set-AlmConfigBuildValidationBaselineReleaseInFile'; Settings = @{ BaselineRelease = '@TEST' } }
    ) {
        $configPath = Join-Path $TestDrive ([guid]::NewGuid().ToString('N') + '.psd1')
        & $Setter -ConfigPath $configPath -CreateIfMissing @Settings -WhatIf | Should -BeFalse
        Test-Path $configPath | Should -BeFalse
        Set-Content $configPath -Value '@{ preserved = 42 }'
        $before = [System.IO.File]::ReadAllBytes($configPath)
        & $Setter -ConfigPath $configPath @Settings -WhatIf | Should -BeFalse
        [System.IO.File]::ReadAllBytes($configPath) | Should -Be $before
    }

    It 'does not authenticate or create application secrets under WhatIf' {
        Mock Get-AuthToken { throw 'Unexpected authentication' }
        Mock Invoke-RestMethod { throw 'Unexpected Graph request' }
        New-EntraIdApplicationSecret -ApplicationObjectId application-id -TenantId example.com -WhatIf
        Should -Invoke Get-AuthToken -Times 0 -Exactly
        Should -Invoke Invoke-RestMethod -Times 0 -Exactly
    }

    It 'returns the generated secret after an approved Graph request' {
        Mock Get-AuthToken { [pscustomobject]@{ AccessToken = 'fake-token' } }
        Mock Invoke-RestMethod { [pscustomobject]@{ secretText = 'fake-generated-secret' } }
        New-EntraIdApplicationSecret -ApplicationObjectId application-id -TenantId example.com -Confirm:$false | Should -Be 'fake-generated-secret'
        Should -Invoke Invoke-RestMethod -Times 1 -Exactly -ParameterFilter {
            $Uri -eq 'https://graph.microsoft.com/v1.0/applications/application-id/addPassword' -and $Method -eq 'Post' -and
                $Headers.Authorization -eq 'Bearer fake-token' -and ($Body | ConvertFrom-Json).passwordCredential.displayName -eq 'ALM4Dataverse Setup'
        }
    }

    It 'propagates authentication failures before issuing a secret creation request' {
        Mock Get-AuthToken { throw 'Authentication denied' }
        Mock Invoke-RestMethod { throw 'Unexpected Graph request' }
        { New-EntraIdApplicationSecret -ApplicationObjectId application-id -TenantId example.com -Confirm:$false } | Should -Throw '*Authentication denied*'
        Should -Invoke Invoke-RestMethod -Times 0 -Exactly
    }
}

Describe 'Setup publication decisions' {
    BeforeEach {
        Mock Write-SetupGuidance {}
        Mock Read-TextWithDefault { $DefaultValue }
    }

    It 'supports direct, alternate-branch, and PR publication without contacting a provider' -ForEach @(
        @{ Selection = 0; Mode = 'Direct'; ExpectedBranch = 'main' }
        @{ Selection = 1; Mode = 'Direct'; ExpectedBranch = 'main' }
        @{ Selection = 2; Mode = 'PullRequest'; ExpectedBranch = '' }
    ) {
        Mock Select-FromMenu { $Selection }
        $plan = Get-RepoChangePublishPlan -ProviderName GitHub -RepositoryName Repo -BaseBranch main -DefaultCommitMessage 'Commit' -DefaultPullRequestTitle 'PR'
        $plan.Mode | Should -Be $Mode
        $plan.TargetBranch | Should -Be main
        if ($ExpectedBranch) { $plan.BranchName | Should -Be $ExpectedBranch }
        else { $plan.BranchName | Should -Match '^alm4dataverse/Repo-main-\d{14}$'; $plan.PullRequestTitle | Should -Be PR }
    }

    It 'supports branch-targeted publication choices' -ForEach @(
        @{ Selection = 0; Mode = 'Direct' }
        @{ Selection = 1; Mode = 'PullRequest' }
    ) {
        Mock Select-FromMenu { $Selection }
        $plan = Get-BranchTargetedRepoChangePublishPlan -ProviderName GitHub -RepositoryName Repo -TargetBranch develop -DefaultCommitMessage 'Commit' -DefaultPullRequestTitle 'PR'
        $plan.Mode | Should -Be $Mode
        $plan.TargetBranch | Should -Be develop
    }

    It 'rejects cancelled publication choices' {
        Mock Select-FromMenu { $null }
        { Get-RepoChangePublishPlan -ProviderName GitHub -RepositoryName Repo -BaseBranch main -DefaultCommitMessage 'Commit' -DefaultPullRequestTitle 'PR' } | Should -Throw '*No repository publish option selected*'
        { Get-BranchTargetedRepoChangePublishPlan -ProviderName GitHub -RepositoryName Repo -TargetBranch main -DefaultCommitMessage 'Commit' -DefaultPullRequestTitle 'PR' } | Should -Throw '*No repository publish option selected*'
    }

    It 'offers the default branch before a new repository has configured branches' {
        Mock Select-FromMenu { 0 }
        $plan = Get-SetupSingleBranchPublishPlan `
            -ProviderName GitHub `
            -RepositoryName Repo `
            -DefaultBranch main `
            -BranchStates @() `
            -DefaultCommitMessage 'Commit' `
            -DefaultPullRequestDescription 'PR'

        $plan.Mode | Should -Be 'Direct'
        $plan.TargetBranch | Should -Be 'main'
    }
}

Describe 'Development ALM4Dataverse reference resolution' {
    It 'uses the commit for a detached linked worktree' {
        $repositoryPath = Join-Path $TestDrive 'development-reference-repository'
        $worktreePath = Join-Path $TestDrive 'development-reference-worktree'
        New-Item -ItemType Directory -Path $repositoryPath -Force | Out-Null

        & git -C $repositoryPath init --quiet
        if ($LASTEXITCODE -ne 0) { throw 'Failed to initialize the resolver test repository.' }
        Set-Content -LiteralPath (Join-Path $repositoryPath 'test.txt') -Value 'test'
        & git -C $repositoryPath add test.txt
        if ($LASTEXITCODE -ne 0) { throw 'Failed to stage the resolver test file.' }
        & git -C $repositoryPath -c user.name=SetupTest -c user.email=setup-test@example.invalid commit --quiet -m 'Test resolver'
        if ($LASTEXITCODE -ne 0) { throw 'Failed to create the resolver test commit.' }
        $expectedCommit = (& git -C $repositoryPath rev-parse HEAD).Trim()
        & git -C $repositoryPath worktree add --quiet --detach $worktreePath HEAD
        if ($LASTEXITCODE -ne 0) { throw 'Failed to create the detached resolver test worktree.' }

        Resolve-DevelopmentDefaultAlm4DataverseRef -PrimaryRepositoryPath $worktreePath -FallbackRef stable |
            Should -Be $expectedCommit
    }
}

AfterAll {
    $env:DISPLAY = $script:originalDisplay
    $env:WAYLAND_DISPLAY = $script:originalWaylandDisplay
}

Describe 'Setup entrypoint call signatures' {
    It 'passes only parameters that the shared setup functions declare' {
        $commonParameters = @(
            'Verbose', 'Debug', 'ErrorAction', 'WarningAction', 'InformationAction',
            'ErrorVariable', 'WarningVariable', 'InformationVariable', 'OutVariable',
            'OutBuffer', 'PipelineVariable', 'ProgressAction'
        )
        $functionParameters = @{}
        Get-ChildItem -Path (Join-Path $repoRoot 'setup') -Recurse -Filter '*.ps1' | ForEach-Object {
            $tokens = $null
            $parseErrors = $null
            $fileAst = [System.Management.Automation.Language.Parser]::ParseFile($_.FullName, [ref]$tokens, [ref]$parseErrors)
            $fileAst.FindAll({ param($node) $node -is [System.Management.Automation.Language.FunctionDefinitionAst] }, $true) |
                ForEach-Object {
                    $parameters = if ($_.Body.ParamBlock) { @($_.Body.ParamBlock.Parameters) } else { @() }
                    $declaredNames = @($parameters | ForEach-Object { $_.Name.VariablePath.UserPath })
                    $acceptsRemaining = @($parameters | Where-Object {
                            $_.Attributes | Where-Object { $_ -is [System.Management.Automation.Language.AttributeAst] } |
                                Where-Object { $_.NamedArguments | Where-Object { $_.ArgumentName -eq 'ValueFromRemainingArguments' } }
                        }).Count -gt 0
                    $functionParameters[$_.Name] = @{ Names = $declaredNames; AcceptsRemaining = $acceptsRemaining }
                }
        }

        $violations = @()
        foreach ($entrypointName in @('setup-azdo.ps1', 'setup-github.ps1', 'setup-gitlab.ps1')) {
            $tokens = $null
            $parseErrors = $null
            $entrypointAst = [System.Management.Automation.Language.Parser]::ParseFile(
                (Join-Path $repoRoot $entrypointName), [ref]$tokens, [ref]$parseErrors)
            $entrypointAst.FindAll({ param($node) $node -is [System.Management.Automation.Language.CommandAst] }, $true) |
                ForEach-Object {
                    $commandName = $_.GetCommandName()
                    if (-not $commandName -or -not $functionParameters.ContainsKey($commandName)) {
                        return
                    }

                    $definition = $functionParameters[$commandName]
                    if ($definition.AcceptsRemaining) {
                        return
                    }

                    foreach ($element in $_.CommandElements) {
                        if ($element -isnot [System.Management.Automation.Language.CommandParameterAst]) {
                            continue
                        }
                        $parameterName = $element.ParameterName
                        if ($parameterName -in $commonParameters) {
                            continue
                        }
                        # PowerShell binds unambiguous parameter prefixes.
                        if (@($definition.Names | Where-Object { $_ -like "$parameterName*" }).Count -eq 0) {
                            $violations += ('{0}:{1} {2} -{3}' -f $entrypointName, $_.Extent.StartLineNumber, $commandName, $parameterName)
                        }
                    }
                }
        }

        $violations | Should -BeNullOrEmpty
    }
}

Describe 'Setup data configuration' {
    BeforeEach {
        $script:dataPrompts = [System.Collections.Generic.List[string]]::new()
        $script:dataMenuSelections = [System.Collections.Generic.Queue[object]]::new()
        $script:dataTableCalls = 0
        $script:dataMainMenuItems = @()
        $script:dataAdvancedMenuItems = @()
        $script:dataAdvancedMenuSections = @()
        Mock Write-Section {}
        Mock Show-SetupDataEntriesTable { $script:dataTableCalls++ }
        Mock Select-FromMenu {
            if ($Title -eq 'Configure configuration data') {
                $script:dataMainMenuItems = @($Items)
            }
            if ($Title -eq 'Data scheduling settings') {
                $script:dataAdvancedMenuItems = @($Items)
                $script:dataAdvancedMenuSections = @($MenuSections)
            }
            $selection = $script:dataMenuSelections.Dequeue()
            if ($selection -is [System.Collections.IDictionary] -and $selection.Contains('Kind')) {
                return [pscustomobject]$selection
            }
            $selection
        }
        Mock Read-TextWithDefault {
            $script:dataPrompts.Add([string]$Prompt)
            switch -Wildcard ([string]$Prompt) {
                'Table logical name*' { return 'contact' }
                'Dependency name*' { return 'contact' }
                'Folder path*' { return $DefaultValue }
                'Columns to export*' { return 'emailaddress1' }
                'Natural-key*' { return 'emailaddress1' }
                'Depends on*' { return '' }
                'Advanced editing*' { return "@{ tableName = 'queue'; dependsOn = @() }" }
                default { return $DefaultValue }
            }
        }
        Mock Read-YesNo { $true }
        Mock Show-SetupFilePreview {}
        Mock Wait-ForUserAcknowledgement {}
    }

    It 'reads committed data and normalizes table-name shorthand' {
        $path = Join-Path $TestDrive 'alm-config.psd1'
        Set-Content -LiteralPath $path -Value @'
@{
    data = @(
        'contact'
        @{ tableName = 'account'; dependsOn = @() }
    )
}
'@

        $entries = Get-SetupDataEntriesFromConfig -ConfigPath $path

        $entries.Count | Should -Be 2
        $entries[0].tableName | Should -Be 'contact'
        $entries[1].tableName | Should -Be 'account'
        $entries[1].dependsOn.Count | Should -Be 0
    }

    It 'returns no entries when the file or data setting is absent' {
        @(Get-SetupDataEntriesFromConfig -ConfigPath (Join-Path $TestDrive 'missing.psd1')).Count | Should -Be 0
        $path = Join-Path $TestDrive 'no-data.psd1'
        Set-Content -LiteralPath $path -Value "@{`n    provider = 'GitHub'`n}"
        @(Get-SetupDataEntriesFromConfig -ConfigPath $path).Count | Should -Be 0
    }

    It 'infers the table from a single fetchXml entity' {
        $fetchXml = '<fetch><entity name="queue"><attribute name="name" /></entity></fetch>'
        $entries = @(ConvertFrom-SetupDataText -Text "@(@{ fetchXml = '$fetchXml' })")

        $entries.Count | Should -Be 1
        Get-SetupDataTableName -Entry $entries[0] | Should -Be 'queue'
        Get-SetupDataJobName -Entry $entries[0] | Should -Be 'queue'
        Get-SetupDataEntryPath -Entry $entries[0] | Should -Be 'data/queue'
        Get-SetupDataEntryLabel -Entry $entries[0] | Should -Be 'queue -> data/queue'
    }

    It 'rejects invalid or ambiguous fetchXml and mixed query styles' {
        { ConvertFrom-SetupDataText -Text "@(@{ fetchXml = '<not-xml' })" } | Should -Throw '*not valid XML*'
        { ConvertFrom-SetupDataText -Text "@(@{ fetchXml = '<fetch><entity name=""a"" /><entity name=""b"" /></fetch>' })" } | Should -Throw '*exactly one top-level entity*'
        { ConvertFrom-SetupDataText -Text "@(@{ fetchXml = '<fetch><entity name=""queue"" /></fetch>'; columns = @('name') })" } | Should -Throw '*combines fetchXml with columns*'
        { ConvertFrom-SetupDataText -Text "@(@{ tableName = 'account'; fetchXml = '<fetch><entity name=""queue"" /></fetch>' })" } | Should -Throw '*does not match the fetchXml entity*'
    }

    It 'rejects duplicate names, duplicate folders, unknown dependencies and cycles' {
        { Test-SetupDataEntry -Entries @(@{ tableName = 'contact' }, @{ tableName = 'contact' }) } |
            Should -Throw '*used more than once*'
        { Test-SetupDataEntry -Entries @(@{ tableName = 'contact'; name = 'one'; path = 'data/shared' }, @{ tableName = 'account'; name = 'two'; path = 'data/shared' }) } |
            Should -Throw '*used by more than one entry*'
        { Test-SetupDataEntry -Entries @(@{ tableName = 'contact'; dependsOn = @('missing') }) } |
            Should -Throw '*unknown job*'
        { Test-SetupDataEntry -Entries @(@{ tableName = 'contact'; dependsOn = @('contact') }) } |
            Should -Throw '*must not depend on itself*'
        { Test-SetupDataEntry -Entries @(@{ tableName = 'contact'; name = 'one'; path = 'data/one'; dependsOn = @('two') }, @{ tableName = 'account'; name = 'two'; path = 'data/two'; dependsOn = @('one') }) } |
            Should -Throw '*contain a cycle*'
        { Test-SetupDataEntry -Entries @(@{ tableName = 'contact'; dependsOn = @('data:missing') }) } |
            Should -Throw '*unknown job*'
        { Test-SetupDataEntry -Entries @(@{ tableName = 'contact'; name = 'one'; path = 'data/one'; dependsOn = @('data:two') }, @{ tableName = 'account'; name = 'two'; path = 'data/two'; dependsOn = @('data:one') }) } |
            Should -Throw '*contain a cycle*'
        { Test-SetupDataEntry -Entries @(
                @{ tableName = 'contact'; path = 'data/contact'; dependsOn = @('phase:postImport', 'data:*') }
                @{ tableName = 'account'; name = 'people'; path = 'data/people'; dependsOn = @('data:contact', 'solution:*') }
            ) } | Should -Not -Throw
    }

    It 'rejects an explicit blank or non-string data job name' {
        { Test-SetupDataEntry -Entries @(@{ tableName = 'contact'; name = '' }) } |
            Should -Throw "*'name' must be a non-empty string*"
        { Test-SetupDataEntry -Entries @(@{ tableName = 'contact'; name = 5 }) } |
            Should -Throw "*'name' must be a non-empty string*"
        { Test-SetupDataEntry -Entries @(@{ tableName = 'contact'; name = $null }) } |
            Should -Not -Throw
    }

    It 'serializes scriptblocks and round-trips them through the text editor' {
        $entries = @(
            @{
                tableName = 'contact'
                onDelete = { param($Records, $Entry, $Context) $null = $Entry; $Context.Removed += @($Records) }
            }
        )

        $text = ConvertTo-SetupDataEntriesText -Entries $entries
        $text | Should -Match 'param\(\$Records'

        $parsed = @(ConvertFrom-SetupDataText -Text $text)
        $parsed.Count | Should -Be 1
        (Get-SetupDataValue -Entry $parsed[0] -Name 'onDelete') | Should -Not -BeNullOrEmpty
    }

    It 'replaces only the data value and preserves surrounding configuration text' {
        $path = Join-Path $TestDrive 'replace.psd1'
        Set-Content -LiteralPath $path -Value @'
@{
    # provider comment
    provider = 'GitHub'
    data = @(
        @{ tableName = 'old' }
    )
    branches = @{ main = @{} }
}
'@

        $changed = Set-AlmConfigDataInFile -ConfigPath $path -Data @(@{ tableName = 'contact'; idProperties = @('emailaddress1') })

        $changed | Should -BeTrue
        $content = Get-Content -LiteralPath $path -Raw
        $content | Should -Match '# provider comment'
        $configuration = Import-PowerShellDataFile -LiteralPath $path
        $configuration.provider | Should -Be 'GitHub'
        $configuration.data.Count | Should -Be 1
        $configuration.data[0].tableName | Should -Be 'contact'
        $configuration.data[0].idProperties | Should -Be @('emailaddress1')
        $configuration.branches.ContainsKey('main') | Should -BeTrue
    }

    It 'inserts a missing data value and can create the file from a template' {
        $path = Join-Path $TestDrive 'insert.psd1'
        Set-Content -LiteralPath $path -Value "@{`n    provider = 'GitHub'`n}"

        Set-AlmConfigDataInFile -ConfigPath $path -Data @(@{ tableName = 'contact' }) | Should -BeTrue
        (Import-PowerShellDataFile -LiteralPath $path).data[0].tableName | Should -Be 'contact'

        $templatePath = Join-Path $TestDrive 'template.psd1'
        Set-Content -LiteralPath $templatePath -Value "@{`n    provider = 'GitHub'`n}"
        $newPath = Join-Path $TestDrive 'created.psd1'
        Set-AlmConfigDataInFile -ConfigPath $newPath -Data @(@{ tableName = 'account' }) -CreateIfMissing -TemplatePath $templatePath | Should -BeTrue
        $created = Import-PowerShellDataFile -LiteralPath $newPath
        $created.provider | Should -Be 'GitHub'
        $created.data[0].tableName | Should -Be 'account'
    }

    It 'preserves the file for null data, WhatIf and a missing file without CreateIfMissing' {
        $path = Join-Path $TestDrive 'preserve.psd1'
        Set-Content -LiteralPath $path -Value "@{`n    data = @(@{ tableName = 'contact' })`n}"
        $before = Get-FileHash -LiteralPath $path

        Set-AlmConfigDataInFile -ConfigPath $path -Data $null | Should -BeFalse
        Set-AlmConfigDataInFile -ConfigPath $path -Data @(@{ tableName = 'account' }) -WhatIf | Should -BeFalse
        (Get-FileHash -LiteralPath $path).Hash | Should -Be $before.Hash
        { Set-AlmConfigDataInFile -ConfigPath (Join-Path $TestDrive 'missing.psd1') -Data @(@{ tableName = 'contact' }) } |
            Should -Throw '*not found*'
    }

    It 'adds a data entry through the collection menu' {
        $script:dataMenuSelections.Enqueue(0) # Add a data entry
        $script:dataMenuSelections.Enqueue(4) # Columns
        $script:dataMenuSelections.Enqueue(5) # Natural key
        $script:dataMenuSelections.Enqueue(6) # Removed records
        $script:dataMenuSelections.Enqueue(0) # Delete removed records
        $script:dataMenuSelections.Enqueue(10) # Done in the entry submenu
        $script:dataMenuSelections.Enqueue(4) # Done in the data menu

        $result = Invoke-SetupDataConfigurationEditor -Entries @() -HelpDocRelativePath 'docs/usage/versioning-configuration-data.md' -HelpRef 'stable'

        $result.Changed | Should -BeTrue
        $result.Entries.Count | Should -Be 1
        $result.Entries[0].tableName | Should -Be 'contact'
        $result.Entries[0].columns | Should -Be @('emailaddress1')
        $result.Entries[0].idProperties | Should -Be @('emailaddress1')
        $result.Entries[0].ContainsKey('onDelete') | Should -BeFalse
        $result.Entries[0].ContainsKey('dependsOn') | Should -BeFalse
        $script:dataTableCalls | Should -Be 0
        $script:dataMainMenuItems[0] | Should -Be 'Add a data entry'
        $script:dataMainMenuItems[1] | Should -Be 'Convert a CMT schema'
        $script:dataMainMenuItems[2] | Should -Match 'contact'
        $script:dataMainMenuItems[2] | Should -Match 'removal: Delete'
        $script:dataMainMenuItems[2] | Should -Match 'depends on: Previous entries'
        $script:dataMainMenuItems[-1] | Should -Be 'Done'
    }

    It 'opens the add flow directly from a data subitem' {
        $script:dataMenuSelections.Enqueue(4) # Columns
        $script:dataMenuSelections.Enqueue(5) # Natural key
        $script:dataMenuSelections.Enqueue(6) # Removed records
        $script:dataMenuSelections.Enqueue(0) # Delete removed records
        $script:dataMenuSelections.Enqueue(10) # Done in the entry submenu

        $result = Invoke-SetupDataConfigurationEditor `
            -Entries @() `
            -HelpDocRelativePath 'docs/usage/versioning-configuration-data.md' `
            -HelpRef 'stable' `
            -InitialEditTarget ([pscustomobject]@{ Kind = 'AddDataEntry' })

        $result.Changed | Should -BeTrue
        $result.Entries.Count | Should -Be 1
        $result.Entries[0].tableName | Should -Be 'contact'
        $script:dataMenuSelections.Count | Should -Be 0
    }

    It 'edits every field of one data entry through its submenu' {
        $availableTables = @(
            [pscustomobject]@{ LogicalName = 'account'; DisplayName = 'Account' }
            [pscustomobject]@{ LogicalName = 'contact'; DisplayName = 'Contact' }
        )
        Mock Read-TextWithDefault {
            switch -Wildcard ([string]$Prompt) {
                'Dependency name*' { return 'people' }
                'Folder path*' { return 'data/people' }
                'Columns to export*' { return 'emailaddress1' }
                'Natural-key*' { return 'emailaddress1' }
                'Depends on*' { return 'none' }
                'Advanced editing*' {
                    return "@{ tableName = 'account'; name = 'people'; path = 'data/people'; columns = @('emailaddress1'); idProperties = @('emailaddress1'); onDelete = 'deactivate'; dependsOn = @() }"
                }
                default { return $DefaultValue }
            }
        }
        $script:dataMenuSelections.Enqueue(0) # Table
        $script:dataMenuSelections.Enqueue(1) # Account
        $script:dataMenuSelections.Enqueue(2) # Dependency name
        $script:dataMenuSelections.Enqueue(3) # Folder
        $script:dataMenuSelections.Enqueue(4) # Columns
        $script:dataMenuSelections.Enqueue(5) # Natural key
        $script:dataMenuSelections.Enqueue(6) # Removed records
        $script:dataMenuSelections.Enqueue(1) # Deactivate
        $script:dataMenuSelections.Enqueue(7) # Dependencies
        $script:dataMenuSelections.Enqueue(9) # Advanced editing
        $script:dataMenuSelections.Enqueue(10) # Done

        $result = Read-SetupDataEntry `
            -ExistingEntry @{ tableName = 'contact' } `
            -OtherEntries @() `
            -AvailableTables $availableTables `
            -HelpDocRelativePath 'docs/usage/versioning-configuration-data.md' `
            -HelpRef 'stable'

        $result.tableName | Should -Be 'account'
        $result.name | Should -Be 'people'
        $result.path | Should -Be 'data/people'
        $result.columns | Should -Be @('emailaddress1')
        $result.idProperties | Should -Be @('emailaddress1')
        $result.onDelete | Should -Be 'deactivate'
        $result.dependsOn.Count | Should -Be 0
    }

    It 'accepts bare and qualified data job dependencies in the entry editor' {
        $script:dependencyAnswers = [System.Collections.Generic.Queue[string]]::new()
        foreach ($answer in @('account', 'data:account')) { $script:dependencyAnswers.Enqueue($answer) }
        Mock Read-TextWithDefault {
            if ($Prompt -like 'Depends on*') { return $script:dependencyAnswers.Dequeue() }
            throw "Unexpected text prompt: $Prompt"
        }

        $bare = Read-SetupDataDependency `
            -EffectiveName 'people' `
            -OtherEntries @(@{ tableName = 'account' }) `
            -HelpDocRelativePath 'docs/usage/versioning-configuration-data.md' `
            -HelpRef 'stable'
        $qualified = Read-SetupDataDependency `
            -EffectiveName 'people' `
            -OtherEntries @(@{ tableName = 'account' }) `
            -HelpDocRelativePath 'docs/usage/versioning-configuration-data.md' `
            -HelpRef 'stable'

        $bare.Names | Should -Be @('account')
        $qualified.Names | Should -Be @('data:account')
    }

    It 'rejects a bare dependency that is not another data job in the entry editor' {
        $script:dependencyAnswers = [System.Collections.Generic.Queue[string]]::new()
        foreach ($answer in @('missing', '')) { $script:dependencyAnswers.Enqueue($answer) }
        Mock Read-TextWithDefault {
            if ($Prompt -like 'Depends on*') { return $script:dependencyAnswers.Dequeue() }
            throw "Unexpected text prompt: $Prompt"
        }
        Mock Write-Host {}

        $result = Read-SetupDataDependency `
            -EffectiveName 'people' `
            -OtherEntries @(@{ tableName = 'account' }) `
            -HelpDocRelativePath 'docs/usage/versioning-configuration-data.md' `
            -HelpRef 'stable'

        $result.Provided | Should -BeFalse
        Should -Invoke Write-Host -Times 1 -Exactly -ParameterFilter {
            $Object -like 'Unknown or self dependency: missing*'
        }
    }

    It 'keeps a sibling dependency when the entry editor returns the entry' {
        $script:dataMenuSelections.Enqueue(10) # Done

        $result = Read-SetupDataEntry `
            -ExistingEntry @{ tableName = 'contact'; name = 'people'; path = 'data/people'; dependsOn = @('account') } `
            -OtherEntries @(@{ tableName = 'account' }) `
            -HelpDocRelativePath 'docs/usage/versioning-configuration-data.md' `
            -HelpRef 'stable'

        $result.dependsOn | Should -Be @('account')
    }

    It 'keeps a sibling dependency saved through the advanced text editor' {
        $script:dataMenuSelections.Enqueue(9) # Advanced editing
        $script:dataMenuSelections.Enqueue(10) # Done
        Mock Read-TextWithDefault {
            if ($Prompt -like 'Advanced editing*') {
                return "@{ tableName = 'contact'; name = 'people'; path = 'data/people'; dependsOn = @('account') }"
            }
            return $DefaultValue
        }

        $result = Read-SetupDataEntry `
            -ExistingEntry @{ tableName = 'contact'; name = 'people'; path = 'data/people' } `
            -OtherEntries @(@{ tableName = 'account' }) `
            -HelpDocRelativePath 'docs/usage/versioning-configuration-data.md' `
            -HelpRef 'stable'

        $result.dependsOn | Should -Be @('account')
    }

    It 'rejects an unknown dependency when the entry editor validates with siblings' {
        $script:dataMenuSelections.Enqueue(10) # Done
        $script:dataMenuSelections.Enqueue($null) # Cancel after the validation error
        Mock Write-Host {}

        $result = Read-SetupDataEntry `
            -ExistingEntry @{ tableName = 'contact'; name = 'people'; path = 'data/people'; dependsOn = @('data:missing') } `
            -OtherEntries @(@{ tableName = 'account' }) `
            -HelpDocRelativePath 'docs/usage/versioning-configuration-data.md' `
            -HelpRef 'stable'

        $result | Should -BeNullOrEmpty
        Should -Invoke Write-Host -Times 1 -Exactly -ParameterFilter {
            $Object -like 'Fix the data entry before continuing: *unknown job*'
        }
    }

    It 'moves a data entry to the top and bottom' {
        $script:dataMenuSelections.Enqueue(4) # Select the third entry
        $script:dataMenuSelections.Enqueue(3) # Move entry
        $script:dataMenuSelections.Enqueue(2) # To the top
        $script:dataMenuSelections.Enqueue(2) # Select queue, now first
        $script:dataMenuSelections.Enqueue(3) # Move entry
        $script:dataMenuSelections.Enqueue(3) # To the bottom
        $script:dataMenuSelections.Enqueue(6) # Done

        $result = Invoke-SetupDataConfigurationEditor `
            -Entries @(@{ tableName = 'contact' }, @{ tableName = 'account' }, @{ tableName = 'queue' }) `
            -HelpDocRelativePath 'docs/usage/versioning-configuration-data.md' `
            -HelpRef 'stable'

        ($result.Entries | ForEach-Object { $_.tableName }) | Should -Be @('contact', 'account', 'queue')
    }

    It 'moves a data entry above another entry' {
        $script:dataMenuSelections.Enqueue(4) # Select the third entry
        $script:dataMenuSelections.Enqueue(3) # Move entry
        $script:dataMenuSelections.Enqueue(0) # Above another entry
        $script:dataMenuSelections.Enqueue(0) # Above the first entry
        $script:dataMenuSelections.Enqueue(6) # Done

        $result = Invoke-SetupDataConfigurationEditor `
            -Entries @(@{ tableName = 'contact' }, @{ tableName = 'account' }, @{ tableName = 'queue' }) `
            -HelpDocRelativePath 'docs/usage/versioning-configuration-data.md' `
            -HelpRef 'stable'

        ($result.Entries | ForEach-Object { $_.tableName }) | Should -Be @('queue', 'contact', 'account')
        $result.Changed | Should -BeTrue
    }

    It 'moves a data entry below another entry' {
        $script:dataMenuSelections.Enqueue(2) # Select the first entry
        $script:dataMenuSelections.Enqueue(3) # Move entry
        $script:dataMenuSelections.Enqueue(1) # Below another entry
        $script:dataMenuSelections.Enqueue(0) # Below the first remaining entry
        $script:dataMenuSelections.Enqueue(6) # Done

        $result = Invoke-SetupDataConfigurationEditor `
            -Entries @(@{ tableName = 'contact' }, @{ tableName = 'account' }, @{ tableName = 'queue' }) `
            -HelpDocRelativePath 'docs/usage/versioning-configuration-data.md' `
            -HelpRef 'stable'

        ($result.Entries | ForEach-Object { $_.tableName }) | Should -Be @('account', 'contact', 'queue')
        $result.Changed | Should -BeTrue
    }

    It 'moves a data entry directly from its table row action' {
        $script:dataMenuSelections.Enqueue(@{ Kind = 'RowAction'; Index = 3; Action = 'MoveUp' })
        $script:dataMenuSelections.Enqueue(5) # Done after the order changes

        $result = Invoke-SetupDataConfigurationEditor `
            -Entries @(@{ tableName = 'contact' }, @{ tableName = 'account' }) `
            -HelpDocRelativePath 'docs/usage/versioning-configuration-data.md' `
            -HelpRef 'stable'

        ($result.Entries | ForEach-Object { $_.tableName }) | Should -Be @('account', 'contact')
        $result.Changed | Should -BeTrue
    }

    It 'edits FetchXML through the per-entry submenu' {
        $script:dataMenuSelections.Enqueue(1) # Query or FetchXML
        $script:dataMenuSelections.Enqueue(1) # Use a FetchXML query
        $script:dataMenuSelections.Enqueue(9) # Done in the entry submenu
        Mock Read-MultilineText { '<fetch><entity name="contact" /></fetch>' }

        $result = Read-SetupDataEntry `
            -ExistingEntry @{ tableName = 'contact' } `
            -OtherEntries @() `
            -HelpDocRelativePath 'docs/usage/versioning-configuration-data.md' `
            -HelpRef 'stable'

        $result.fetchXml | Should -Be '<fetch><entity name="contact" /></fetch>'
        $result.ContainsKey('columns') | Should -BeFalse
    }

    It 'shows one data entry as text without changing it' {
        $script:showPreviewPath = ''
        Mock Show-SetupFilePreview { $script:showPreviewPath = $Path }
        $script:dataMenuSelections.Enqueue(2) # Select first entry
        $script:dataMenuSelections.Enqueue(3) # Show entry as text
        $script:dataMenuSelections.Enqueue(4) # Done

        $result = Invoke-SetupDataConfigurationEditor -Entries @(@{ tableName = 'contact' }) -HelpDocRelativePath 'docs/usage/versioning-configuration-data.md' -HelpRef 'stable'

        $result.Changed | Should -BeFalse
        $result.Entries[0].tableName | Should -Be 'contact'
        $script:showPreviewPath | Should -Match "Data entry 'contact"
    }

    It 'edits one data entry as text' {
        Mock Read-TextWithDefault {
            if ($Prompt -like 'Advanced editing*') {
                return "@{ tableName = 'account'; dependsOn = @() }"
            }
            return $DefaultValue
        }
        $script:dataMenuSelections.Enqueue(2) # Select first entry
        $script:dataMenuSelections.Enqueue(4) # Advanced editing
        $script:dataMenuSelections.Enqueue(4) # Done

        $result = Invoke-SetupDataConfigurationEditor -Entries @(@{ tableName = 'contact' }) -HelpDocRelativePath 'docs/usage/versioning-configuration-data.md' -HelpRef 'stable'

        $result.Changed | Should -BeTrue
        $result.Entries.Count | Should -Be 1
        $result.Entries[0].tableName | Should -Be 'account'
        $result.Entries[0].dependsOn.Count | Should -Be 0
    }

    It 'returns an unchanged result for Done and null for Cancel' {
        $script:dataMenuSelections.Enqueue(3) # Done with no entries
        $done = Invoke-SetupDataConfigurationEditor -Entries @() -HelpDocRelativePath 'docs/usage/versioning-configuration-data.md' -HelpRef 'stable'
        $done.Changed | Should -BeFalse
        $done.Entries.Count | Should -Be 0

        Mock Select-FromMenu { $null }
        Invoke-SetupDataConfigurationEditor -Entries @(@{ tableName = 'contact' }) -HelpDocRelativePath 'docs/usage/versioning-configuration-data.md' -HelpRef 'stable' |
            Should -BeNullOrEmpty
    }

    It 'selects the table from the environment list' {
        $availableTables = @(
            [pscustomobject]@{ LogicalName = 'account'; DisplayName = 'Account' }
            [pscustomobject]@{ LogicalName = 'contact'; DisplayName = 'Contact' }
        )
        $script:dataMenuSelections.Enqueue(0) # Add a data entry
        $script:dataMenuSelections.Enqueue(1) # Select Contact
        $script:dataMenuSelections.Enqueue(10) # Done in the entry submenu
        $script:dataMenuSelections.Enqueue(4) # Done in the data menu

        $result = Invoke-SetupDataConfigurationEditor `
            -Entries @() `
            -AvailableTables $availableTables `
            -HelpDocRelativePath 'docs/usage/versioning-configuration-data.md' `
            -HelpRef 'stable'

        $result.Entries[0].tableName | Should -Be 'contact'
    }

    It 'lists environment tables with display labels and disposes the connection' {
        if (-not ('AlmSetupDataTestConnection' -as [type])) {
            Add-Type -TypeDefinition @'
public class AlmSetupDataTestConnection : System.IDisposable
{
    public bool Disposed;
    public void Dispose() { Disposed = true; }
}
'@
        }
        $script:tableConnection = [AlmSetupDataTestConnection]::new()
        Mock Invoke-WithSpectreStatus { & $ScriptBlock }
        Mock Get-SetupAccessTokenCallback { { 'example-token' } }
        Mock Get-DataverseConnection { $script:tableConnection }
        Mock Get-SetupDataverseTableInfo {
            @(
                [pscustomobject]@{ LogicalName = 'contact'; DisplayName = 'Contact' }
                [pscustomobject]@{ LogicalName = 'account'; DisplayName = 'Account' }
                [pscustomobject]@{ LogicalName = 'account'; DisplayName = 'Duplicate account' }
                [pscustomobject]@{ LogicalName = 'queue' }
            )
        }

        $tables = @(Get-SetupDataverseTableList -EnvironmentUrl 'https://dev.example.com' -TenantId 'example.com')

        $tables.Count | Should -Be 3
        $tables[0].LogicalName | Should -Be 'account'
        $tables[0].DisplayName | Should -Be 'Account'
        $tables[1].LogicalName | Should -Be 'contact'
        $tables[2].LogicalName | Should -Be 'queue'
        $tables[2].DisplayName | Should -Be 'queue'
        $script:tableConnection.Disposed | Should -BeTrue
    }

    It 'reads multi-line text until a period and keeps the default for an empty value' {
        Mock Write-SetupPromptFrame {}
        Mock Show-SetupFilePreview {}
        Mock Show-SetupStatusBarAtBottom {}
        Mock Clear-SetupStatusBarAtBottom {}
        $script:multilineInputs = [System.Collections.Generic.Queue[string]]::new()
        foreach ($line in @('<fetch>', '  <entity name="contact" />', '</fetch>', '.')) {
            $script:multilineInputs.Enqueue($line)
        }
        Mock Read-Host { $script:multilineInputs.Dequeue() }

        $expected = @('<fetch>', '  <entity name="contact" />', '</fetch>') -join [Environment]::NewLine
        Read-MultilineText -Prompt 'FetchXML query' | Should -Be $expected

        $script:multilineInputs.Enqueue('.')
        Read-MultilineText -Prompt 'FetchXML query' -DefaultValue '<fetch />' | Should -Be '<fetch />'
    }

    It 'returns the selected FetchXML deletion mode' {
        $script:dataMenuSelections.Enqueue(1) # Deactivate
        Read-SetupDataDeletionMode -ExistingEntry @{ tableName = 'contact' } -Name 'contact' -HelpDocRelativePath 'docs/usage/versioning-configuration-data.md' -HelpRef 'stable' |
            Should -Be 'deactivate'

        $script:dataMenuSelections.Enqueue(3) # Keep custom scriptblock
        Read-SetupDataDeletionMode -ExistingEntry @{ tableName = 'contact'; onDelete = { param($Records) $null = $Records } } -Name 'contact' -HelpDocRelativePath 'docs/usage/versioning-configuration-data.md' -HelpRef 'stable' |
            Should -Be 'custom'
    }

    It 'validates FetchXML and lets the user edit again after failure' {
        $script:fetchXmlInputs = [System.Collections.Generic.Queue[string]]::new()
        $script:fetchXmlInputs.Enqueue('<fetch><entity name="contact" /></fetch>')
        $script:fetchXmlInputs.Enqueue('<fetch><entity name="contact" /></fetch>')
        Mock Read-MultilineText { $script:fetchXmlInputs.Dequeue() }
        $script:validationCalls = 0
        $validator = {
            param($FetchXml)
            $null = $FetchXml
            $script:validationCalls++
            if ($script:validationCalls -eq 1) { throw 'The attribute does not exist.' }
        }
        $script:dataMenuSelections.Enqueue(0) # Edit FetchXML again

        $result = Read-SetupDataFetchXml `
            -TableName 'contact' `
            -ValidateFetchXml $validator `
            -HelpDocRelativePath 'docs/usage/versioning-configuration-data.md' `
            -HelpRef 'stable'

        $result | Should -Be '<fetch><entity name="contact" /></fetch>'
        $script:validationCalls | Should -Be 2
    }

    It 'lets the user continue with FetchXML that failed validation' {
        Mock Read-MultilineText { '<fetch><entity name="contact" /></fetch>' }
        $validator = { param($FetchXml) $null = $FetchXml; throw 'The attribute does not exist.' }
        $script:dataMenuSelections.Enqueue(1) # Continue with this FetchXML

        $result = Read-SetupDataFetchXml `
            -TableName 'contact' `
            -ValidateFetchXml $validator `
            -HelpDocRelativePath 'docs/usage/versioning-configuration-data.md' `
            -HelpRef 'stable'

        $result | Should -Be '<fetch><entity name="contact" /></fetch>'
    }

    It 'validates FetchXML by executing it and disposes the connection' {
        if (-not ('AlmSetupDataTestConnection' -as [type])) {
            Add-Type -TypeDefinition @'
public class AlmSetupDataTestConnection : System.IDisposable
{
    public bool Disposed;
    public void Dispose() { Disposed = true; }
}
'@
        }
        $script:fetchConnection = [AlmSetupDataTestConnection]::new()
        Mock Invoke-WithSpectreStatus { & $ScriptBlock }
        Mock Get-SetupAccessTokenCallback { { 'example-token' } }
        Mock Get-DataverseConnection { $script:fetchConnection }
        Mock Get-SetupDataverseFetchXmlRecord {}

        Test-SetupDataverseFetchXml `
            -EnvironmentUrl 'https://dev.example.com' `
            -TenantId 'example.com' `
            -FetchXml '<fetch><entity name="contact" /></fetch>'

        $script:fetchConnection.Disposed | Should -BeTrue
    }

    It 'propagates FetchXML execution errors and disposes the connection' {
        $script:fetchConnection = [AlmSetupDataTestConnection]::new()
        Mock Invoke-WithSpectreStatus { & $ScriptBlock }
        Mock Get-SetupAccessTokenCallback { { 'example-token' } }
        Mock Get-DataverseConnection { $script:fetchConnection }
        Mock Get-SetupDataverseFetchXmlRecord { throw 'The attribute does not exist.' }

        { Test-SetupDataverseFetchXml `
                -EnvironmentUrl 'https://dev.example.com' `
                -TenantId 'example.com' `
                -FetchXml '<fetch><entity name="contact" /></fetch>' } |
            Should -Throw '*attribute does not exist*'
        $script:fetchConnection.Disposed | Should -BeTrue
    }

    It 'keeps FetchXML entries intact when editing the common options' {
        $fetchXml = '<fetch><entity name="queue"><attribute name="name" /></entity></fetch>'
        $entry = @{ path = 'data/queues'; fetchXml = $fetchXml; idProperties = @('name') }
        $script:dataMenuSelections.Enqueue(5) # Removed records
        $script:dataMenuSelections.Enqueue(0) # Keep the default delete mode
        $script:dataMenuSelections.Enqueue(9) # Done in the entry submenu

        $edited = Read-SetupDataEntry -ExistingEntry $entry -OtherEntries @() -HelpDocRelativePath 'docs/usage/versioning-configuration-data.md' -HelpRef 'stable'

        $edited.fetchXml | Should -Be $fetchXml
        $edited.ContainsKey('tableName') | Should -BeFalse
        $edited.ContainsKey('columns') | Should -BeFalse
        $script:dataPrompts | Should -Not -Contain 'Table logical name (for example contoso_setting)'
        $script:dataPrompts | Should -Not -Contain 'Columns to export (comma-separated; blank exports all non-system columns)'
    }

    It 'renders the current data jobs in a summary table' {
        { Show-SetupDataEntriesTable -Entries @() } | Should -Not -Throw
        { Show-SetupDataEntriesTable -Entries @(
                @{ tableName = 'contact' }
                @{ tableName = 'account'; dependsOn = @('contact'); onDelete = 'deactivate' }
            ) } | Should -Not -Throw
    }

    It 'summarizes the configured entries and scheduler limit' {
        Get-SetupDataConfigSummary -Entries @() | Should -Be 'Not configured; max parallel data jobs: 2 (default)'
        Get-SetupDataConfigSummary -Entries @(@{ tableName = 'contact' }) |
            Should -Be '1 entry: contact -> data/contact; max parallel data jobs: 2 (default)'
        Get-SetupDataConfigSummary -Entries @(@{ tableName = 'contact'; name = 'people'; path = 'data/people' }, @{ tableName = 'account' }, @{ tableName = 'queue' }) |
            Should -Be '3 entries: people, account; max parallel data jobs: 2 (default)'
        Get-SetupDataConfigSummary `
            -Entries @(@{ tableName = 'contact' }) `
            -JobSettings (Get-SetupDataJobSettings -Config @{ dataJobs = @{ maxParallel = 4 } }) |
            Should -Be '1 entry: contact -> data/contact; max parallel data jobs: 4'
        Get-SetupDataConfigSummary `
            -Entries @(@{ tableName = 'contact' }) `
            -JobSettings (Get-SetupDataJobSettings -Config @{ dataJobs = @{ maxParallel = 1 } }) |
            Should -Be '1 entry: contact -> data/contact; max parallel data jobs: 1 (sequential)'
    }

    It 'creates data subitems with typed icons, scheduling and a direct add action' {
        $items = @(Get-SetupDataMenuItems -Entries @(
                @{ tableName = 'contact' }
                @{ tableName = 'account' }
            ))

        $items.Count | Should -Be 5
        $items.Icon | Should -Be @('data', 'data', 'file', 'settings', 'plus')
        $items[0].Target.Kind | Should -Be 'DataEntry'
        $items[0].Target.Label | Should -Be $items[0].Label
        $items[2].Label | Should -Be 'Convert a CMT schema'
        $items[2].Target.Kind | Should -Be 'ConvertCmtSchema'
        $items[3].Label | Should -Be 'Advanced settings - max parallel data jobs: 2 (default)'
        $items[3].Target.Kind | Should -Be 'DataAdvancedSettings'
        $items[4].Label | Should -Be 'Add a data entry'
        $items[4].Target.Kind | Should -Be 'AddDataEntry'
    }

    It 'reads default, explicit and invalid dataJobs.maxParallel values' {
        $defaults = Get-SetupDataJobSettings -Config @{}
        $defaults.MaxParallel | Should -BeNullOrEmpty
        $defaults.MaxParallelError | Should -BeNullOrEmpty
        Get-SetupDataJobEffectiveMaxParallel -Settings $defaults | Should -Be 2
        Get-SetupDataJobSettingsSummary -Settings $defaults | Should -Be 'max parallel data jobs: 2 (default)'

        $blank = Get-SetupDataJobSettings -Config @{ dataJobs = @{ maxParallel = '' } }
        $blank.MaxParallel | Should -BeNullOrEmpty
        $blank.MaxParallelError | Should -BeNullOrEmpty

        $explicit = Get-SetupDataJobSettings -Config @{ dataJobs = @{ maxParallel = 6 } }
        $explicit.MaxParallel | Should -Be 6
        $explicit.MaxParallelError | Should -BeNullOrEmpty
        Get-SetupDataJobSettingsSummary -Settings $explicit | Should -Be 'max parallel data jobs: 6'
        Get-SetupDataJobSettingsSummary -Settings (Get-SetupDataJobSettings -Config @{ dataJobs = @{ maxParallel = 1 } }) |
            Should -Be 'max parallel data jobs: 1 (sequential)'

        $invalid = Get-SetupDataJobSettings -Config @{ dataJobs = @{ maxParallel = 9 } }
        $invalid.MaxParallel | Should -BeNullOrEmpty
        $invalid.MaxParallelError | Should -Match 'between 1 and 8'
        Get-SetupDataJobSettingError -Settings $invalid | Should -Match 'between 1 and 8'
        Get-SetupDataJobSettingsSummary -Settings $invalid | Should -Be 'max parallel data jobs: invalid (expected 1 through 8)'

        $wrongShape = Get-SetupDataJobSettings -Config @{ dataJobs = 'parallel' }
        $wrongShape.MaxParallelError | Should -Match 'hashtable'

        $path = Join-Path $TestDrive 'scheduler-invalid.psd1'
        Set-Content -LiteralPath $path -Value "@{`n    dataJobs = @{ maxParallel = 12 }`n}"
        Get-SetupDataJobSettingsFromConfig -ConfigPath $path |
            Select-Object -ExpandProperty MaxParallelError | Should -Match 'between 1 and 8'
    }

    It 'writes, replaces, inserts and resets dataJobs.maxParallel without rewriting other settings' {
        $path = Join-Path $TestDrive 'scheduler.psd1'
        Set-Content -LiteralPath $path -Value @'
@{
    # provider comment
    provider = 'GitHub'
    dataJobs = @{
        # keeps the scheduler history
        maxParallel = 3
        auditTrail = 'keep'
    }
    branches = @{ main = @{} }
}
'@

        $explicit = Get-SetupDataJobSettings -Config @{ dataJobs = @{ maxParallel = 5 } }
        Set-AlmConfigDataJobSettingsInFile -ConfigPath $path -Settings $explicit | Should -BeTrue
        $content = Get-Content -LiteralPath $path -Raw
        $content | Should -Match '# provider comment'
        $content | Should -Match '# keeps the scheduler history'
        $configuration = Import-PowerShellDataFile -LiteralPath $path
        $configuration.provider | Should -Be 'GitHub'
        $configuration.dataJobs.maxParallel | Should -Be 5
        $configuration.dataJobs.auditTrail | Should -Be 'keep'
        $configuration.branches.ContainsKey('main') | Should -BeTrue

        Set-AlmConfigDataJobSettingsInFile -ConfigPath $path -Settings $explicit | Should -BeFalse

        $reset = Copy-SetupDataJobSettings -Settings $explicit
        $reset.MaxParallel = $null
        Set-AlmConfigDataJobSettingsInFile -ConfigPath $path -Settings $reset | Should -BeTrue
        $configuration = Import-PowerShellDataFile -LiteralPath $path
        $configuration.dataJobs.ContainsKey('maxParallel') | Should -BeFalse
        $configuration.dataJobs.auditTrail | Should -Be 'keep'

        Set-Content -LiteralPath $path -Value "@{`n    dataJobs = @{`n        auditTrail = 'keep'`n    }`n}"
        Set-AlmConfigDataJobSettingsInFile -ConfigPath $path -Settings $explicit | Should -BeTrue
        $configuration = Import-PowerShellDataFile -LiteralPath $path
        $configuration.dataJobs.maxParallel | Should -Be 5
        $configuration.dataJobs.auditTrail | Should -Be 'keep'

        Set-Content -LiteralPath $path -Value "@{`n    provider = 'azDO'`n}"
        Set-AlmConfigDataJobSettingsInFile -ConfigPath $path -Settings $explicit | Should -BeTrue
        $configuration = Import-PowerShellDataFile -LiteralPath $path
        $configuration.provider | Should -Be 'azDO'
        $configuration.dataJobs.maxParallel | Should -Be 5

        Set-Content -LiteralPath $path -Value "@{`n    dataJobs = 'parallel'`n}"
        Set-AlmConfigDataJobSettingsInFile -ConfigPath $path -Settings $explicit | Should -BeTrue
        (Import-PowerShellDataFile -LiteralPath $path).dataJobs.maxParallel | Should -Be 5

        $invalid = Get-SetupDataJobSettings -Config @{ dataJobs = @{ maxParallel = 0 } }
        { Set-AlmConfigDataJobSettingsInFile -ConfigPath $path -Settings $invalid } |
            Should -Throw '*between 1 and 8*'
        Set-AlmConfigDataJobSettingsInFile -ConfigPath $path -Settings $explicit -WhatIf | Should -BeFalse
        { Set-AlmConfigDataJobSettingsInFile -ConfigPath (Join-Path $TestDrive 'missing-scheduler.psd1') -Settings $explicit } |
            Should -Throw '*not found*'
    }

    It 'edits the scheduler limit through the advanced settings editor' {
        Mock Read-TextWithDefault { '5' }
        $script:dataMenuSelections.Enqueue(0) # Max parallel data jobs
        $script:dataMenuSelections.Enqueue(2) # Done, now that a reset action is offered

        $result = Invoke-SetupDataAdvancedSettingsEditor `
            -Settings (Get-SetupDataJobSettings -Config @{}) `
            -HelpDocRelativePath 'docs/usage/versioning-configuration-data.md' `
            -HelpRef 'stable'

        $result.Changed | Should -BeTrue
        $result.Settings.MaxParallel | Should -Be 5
        Get-SetupDataJobSettingError -Settings $result.Settings | Should -BeNullOrEmpty
    }

    It 'rejects an invalid scheduler value and keeps prompting' {
        $script:schedulerValues = [System.Collections.Generic.Queue[string]]::new()
        $script:schedulerValues.Enqueue('9')
        $script:schedulerValues.Enqueue('3')
        Mock Read-TextWithDefault { $script:schedulerValues.Dequeue() }
        $script:dataMenuSelections.Enqueue(0) # Max parallel data jobs
        $script:dataMenuSelections.Enqueue(2) # Done, now that a reset action is offered

        $result = Invoke-SetupDataAdvancedSettingsEditor `
            -Settings (Get-SetupDataJobSettings -Config @{}) `
            -HelpDocRelativePath 'docs/usage/versioning-configuration-data.md' `
            -HelpRef 'stable'

        $result.Settings.MaxParallel | Should -Be 3
        $result.Changed | Should -BeTrue
    }

    It 'resets an explicit scheduler limit to the shared default' {
        $settings = Get-SetupDataJobSettings -Config @{ dataJobs = @{ maxParallel = 4 } }
        Mock Read-YesNo { $true }
        $script:dataMenuSelections.Enqueue(1) # Use the shared default
        $script:dataMenuSelections.Enqueue(1) # Done, now that the reset action is gone

        $result = Invoke-SetupDataAdvancedSettingsEditor `
            -Settings $settings `
            -HelpDocRelativePath 'docs/usage/versioning-configuration-data.md' `
            -HelpRef 'stable'

        $result.Changed | Should -BeTrue
        $result.Settings.MaxParallel | Should -BeNullOrEmpty
        Get-SetupDataJobSettingsSummary -Settings $result.Settings | Should -Be 'max parallel data jobs: 2 (default)'
    }

    It 'places the optional scheduler reset action inside the More options section' {
        $settings = Get-SetupDataJobSettings -Config @{ dataJobs = @{ maxParallel = 4 } }
        $script:dataMenuSelections.Enqueue(2) # Done

        Invoke-SetupDataAdvancedSettingsEditor `
            -Settings $settings `
            -HelpDocRelativePath 'docs/usage/versioning-configuration-data.md' `
            -HelpRef 'stable' | Out-Null

        {
            Resolve-SetupMenuSection `
                -Items $script:dataAdvancedMenuItems `
                -MenuSections $script:dataAdvancedMenuSections | Out-Null
        } | Should -Not -Throw
    }

    It 'returns null when the advanced settings editor is cancelled' {
        Mock Select-FromMenu { $null }
        Invoke-SetupDataAdvancedSettingsEditor `
            -Settings (Get-SetupDataJobSettings -Config @{}) `
            -HelpDocRelativePath 'docs/usage/versioning-configuration-data.md' `
            -HelpRef 'stable' | Should -BeNullOrEmpty
    }

    It 'opens the scheduler editor from a data advanced subitem' {
        Mock Read-TextWithDefault { '6' }
        $script:dataMenuSelections.Enqueue(0) # Max parallel data jobs
        $script:dataMenuSelections.Enqueue(2) # Done, now that a reset action is offered

        $result = Invoke-SetupDataConfigurationEditor `
            -Entries @(@{ tableName = 'contact' }) `
            -JobSettings (Get-SetupDataJobSettings -Config @{}) `
            -HelpDocRelativePath 'docs/usage/versioning-configuration-data.md' `
            -HelpRef 'stable' `
            -InitialEditTarget ([pscustomobject]@{ Kind = 'DataAdvancedSettings' })

        $result.JobSettingsChanged | Should -BeTrue
        $result.EntriesChanged | Should -BeFalse
        $result.Changed | Should -BeTrue
        $result.JobSettings.MaxParallel | Should -Be 6
        $result.Entries[0].tableName | Should -Be 'contact'
    }

    It 'converts a complex CMT schema with filters, matching, order and write flags' {
        $schemaPath = Join-Path $TestDrive 'complex-cmt-schema.xml'
        Set-Content -LiteralPath $schemaPath -Value @'
<entities dateMode="absolute">
  <entityImportOrder>
    <entityName>contoso_category</entityName>
    <entityName>missing_table</entityName>
    <entityName>contoso_setting</entityName>
  </entityImportOrder>
  <entity name="contoso_setting" displayname="Setting" etc="1" primaryidfield="contoso_settingid" primarynamefield="contoso_name" disableplugins="true" skipupdate="true">
    <fields>
      <field name="contoso_settingid" displayname="Setting" type="guid" primaryKey="true" />
      <field name="contoso_name" displayname="Name" type="string" updateCompare="true" />
      <field name="contoso_value" displayname="Value" type="string" />
      <field name="contoso_categoryid" displayname="Category" type="lookup" lookupType="contoso_category" />
    </fields>
    <filter>&lt;fetch distinct="true"&gt;
  &lt;entity name="contoso_setting"&gt;
    &lt;filter type="or"&gt;
      &lt;filter type="and"&gt;
        &lt;condition attribute="contoso_name" operator="eq" value="Main" /&gt;
      &lt;/filter&gt;
      &lt;link-entity name="contoso_category" from="contoso_categoryid" to="contoso_categoryid" alias="category"&gt;
        &lt;filter&gt;&lt;condition attribute="contoso_name" operator="eq" value="Core" /&gt;&lt;/filter&gt;
      &lt;/link-entity&gt;
    &lt;/filter&gt;
  &lt;/entity&gt;
&lt;/fetch&gt;</filter>
    <relationships>
      <relationship name="contoso_setting_category" manyToMany="true" isreflexive="false" relatedEntityName="contoso_category" m2mTargetEntity="contoso_category" m2mTargetEntityPrimaryKey="contoso_categoryid" />
    </relationships>
  </entity>
  <entity name="contoso_category" displayname="Category" etc="2" primaryidfield="contoso_categoryid" primarynamefield="contoso_name" disableplugins="false" forcecreate="true">
    <fields>
      <field name="contoso_categoryid" displayname="Category" type="guid" primaryKey="true" />
      <field name="contoso_name" displayname="Name" type="string" updateCompare="true" />
    </fields>
  </entity>
</entities>
'@

        $result = ConvertFrom-SetupDataCmtSchema -Path $schemaPath

        $result.Entries.Count | Should -Be 2
        $result.Entries[0].tableName | Should -Be 'contoso_category'
        $result.Entries[1].tableName | Should -Be 'contoso_setting'
        $result.Entries[0].columns | Should -Be @('contoso_categoryid', 'contoso_name')
        $result.Entries[0].matchOn | Should -Be @('contoso_name')
        $result.Entries[0].createOnly | Should -BeTrue
        $result.Entries[0].onDelete | Should -Be 'none'

        $convertedSetting = $result.Entries[1]
        $convertedSetting.Contains('columns') | Should -BeFalse
        $convertedSetting.noUpdate | Should -BeTrue
        $convertedSetting.matchOn | Should -Be @('contoso_name')
        $convertedSetting.onDelete | Should -Be 'none'
        [xml]$fetchDocument = $convertedSetting.fetchXml
        $fetchDocument.fetch.distinct | Should -Be 'true'
        $queryEntity = $fetchDocument.fetch.entity
        $queryEntity.name | Should -Be 'contoso_setting'
        @($queryEntity.attribute | ForEach-Object { $_.name }) |
            Should -Be @('contoso_settingid', 'contoso_name', 'contoso_value', 'contoso_categoryid')
        @($queryEntity.SelectNodes('.//condition')).Count | Should -Be 2
        @($queryEntity.SelectNodes('.//link-entity')).Count | Should -Be 1
        $result.Warnings.Count | Should -Be 3
        $result.Warnings | Should -Contain "entityImportOrder references unknown entity 'missing_table'; it was ignored."
    }

    It 'converts bare CMT filters into FetchXML and rejects invalid schema shapes' {
        $schemaPath = Join-Path $TestDrive 'bare-filter-schema.xml'
        Set-Content -LiteralPath $schemaPath -Value @'
<entities>
  <entity name="contoso_setting" displayname="Setting" etc="1" primaryidfield="contoso_settingid" primarynamefield="contoso_name">
    <fields>
      <field name="contoso_settingid" displayname="Setting" type="guid" primaryKey="true" />
      <field name="contoso_name" displayname="Name" type="string" />
    </fields>
    <filter>
      <filter type="and">
        <condition attribute="contoso_name" operator="eq" value="Main" />
      </filter>
    </filter>
  </entity>
</entities>
'@
        $converted = ConvertFrom-SetupDataCmtSchema -Path $schemaPath
        [xml]$fetchDocument = $converted.Entries[0].fetchXml
        $fetchDocument.fetch.entity.name | Should -Be 'contoso_setting'
        @($fetchDocument.fetch.entity.attribute).Count | Should -Be 2
        $fetchDocument.fetch.entity.filter.condition.attribute | Should -Be 'contoso_name'

        { ConvertFrom-SetupDataCmtSchema -Path (Join-Path $TestDrive 'missing.xml') } | Should -Throw '*not found*'
        $rootPath = Join-Path $TestDrive 'wrong-root.xml'
        Set-Content -LiteralPath $rootPath -Value '<schema />'
        { ConvertFrom-SetupDataCmtSchema -Path $rootPath } | Should -Throw '*<entities> root*'

        $invalidOrEmpty = @(
            @{ Name = 'empty'; Content = '<entities />'; Pattern = '*no <entity>*' }
            @{ Name = 'bad-table'; Content = '<entities><entity name="a-b" /></entities>'; Pattern = '*valid table logical name*' }
            @{ Name = 'duplicate'; Content = '<entities><entity name="contact" /><entity name="contact" /></entities>'; Pattern = '*more than once*' }
            @{ Name = 'no-fields'; Content = '<entities><entity name="contact" /></entities>'; Pattern = '*no <fields>*' }
            @{ Name = 'no-field-items'; Content = '<entities><entity name="contact"><fields /></entity></entities>'; Pattern = '*no <field>*' }
            @{ Name = 'bad-boolean'; Content = '<entities><entity name="contact" skipupdate="yes"><fields><field name="contactid" /></fields></entity></entities>'; Pattern = '*invalid Boolean*' }
            @{ Name = 'wrong-filter-table'; Content = '<entities><entity name="contact"><fields><field name="contactid" /></fields><filter>&lt;fetch&gt;&lt;entity name="account" /&gt;&lt;/fetch&gt;</filter></entity></entities>'; Pattern = '*targets table*' }
            @{ Name = 'invalid-filter'; Content = '<entities><entity name="contact"><fields><field name="contactid" /></fields><filter>&lt;not-xml</filter></entity></entities>'; Pattern = '*invalid <filter>*' }
        )
        foreach ($case in $invalidOrEmpty) {
            $casePath = Join-Path $TestDrive "invalid-$($case.Name).xml"
            Set-Content -LiteralPath $casePath -Value $case.Content
            { ConvertFrom-SetupDataCmtSchema -Path $casePath } | Should -Throw $case.Pattern
        }
    }

    It 'preserves direct CMT filter wrappers and attributes in FetchXML' {
        $schemaPath = Join-Path $TestDrive 'direct-filter-schema.xml'
        Set-Content -LiteralPath $schemaPath -Value @'
<entities>
  <entity name="contoso_setting" displayname="Setting" etc="1" primaryidfield="contoso_settingid" primarynamefield="contoso_name">
    <fields>
      <field name="contoso_settingid" displayname="Setting" type="guid" primaryKey="true" />
      <field name="contoso_name" displayname="Name" type="string" />
    </fields>
    <filter type="and">
      <condition attribute="contoso_name" operator="eq" value="Main" />
    </filter>
  </entity>
</entities>
'@
        $converted = ConvertFrom-SetupDataCmtSchema -Path $schemaPath
        [xml]$fetchDocument = $converted.Entries[0].fetchXml
        $fetchDocument.fetch.entity.filter.type | Should -Be 'and'
        $fetchDocument.fetch.entity.filter.condition.attribute | Should -Be 'contoso_name'
        @($fetchDocument.fetch.entity.ChildNodes | Where-Object {
                $_.NodeType -eq [System.Xml.XmlNodeType]::Element -and $_.LocalName -eq 'condition'
            }).Count | Should -Be 0
    }

    It 'appends converted CMT entries through the editor without changing record files' {
        $repositoryRoot = Join-Path $TestDrive 'cmt-repo'
        New-Item -ItemType Directory -Path (Join-Path $repositoryRoot 'cmt') -Force | Out-Null
        New-Item -ItemType Directory -Path (Join-Path $repositoryRoot 'data/contoso_category') -Force | Out-Null
        $recordPath = Join-Path $repositoryRoot 'data/contoso_category/keep.json'
        Set-Content -LiteralPath $recordPath -Value '{"Id":"record-1"}'
        $recordHash = (Get-FileHash -LiteralPath $recordPath).Hash
        Set-Content -LiteralPath (Join-Path $repositoryRoot 'cmt/schema.xml') -Value @'
<entities>
  <entity name="contoso_category" displayname="Category" etc="1" primaryidfield="contoso_categoryid" primarynamefield="contoso_name">
    <fields><field name="contoso_categoryid" type="guid" /><field name="contoso_name" type="string" /></fields>
  </entity>
  <entity name="contoso_setting" displayname="Setting" etc="2" primaryidfield="contoso_settingid" primarynamefield="contoso_name">
    <fields><field name="contoso_settingid" type="guid" /><field name="contoso_name" type="string" /></fields>
  </entity>
</entities>
'@
        Mock Read-SetupDeploymentRepositoryPath { return 'cmt/schema.xml' }

        $result = Invoke-SetupDataConfigurationEditor `
            -Entries @(@{ tableName = 'contact' }) `
            -RepositoryRoot $repositoryRoot `
            -RepositoryBranch 'main' `
            -HelpDocRelativePath 'docs/usage/versioning-configuration-data.md' `
            -HelpRef 'stable' `
            -InitialEditTarget ([pscustomobject]@{ Kind = 'ConvertCmtSchema' })

        $result.EntriesChanged | Should -BeTrue
        @($result.Entries | ForEach-Object { $_.tableName }) | Should -Be @('contact', 'contoso_category', 'contoso_setting')
        $result.Entries[1].onDelete | Should -Be 'none'
        (Get-FileHash -LiteralPath $recordPath).Hash | Should -Be $recordHash
        Test-Path -LiteralPath (Join-Path $repositoryRoot 'data/contoso_setting') | Should -BeFalse
        Should -Invoke Read-SetupDeploymentRepositoryPath -Times 1 -Exactly -ParameterFilter {
            $RequireFile -and $UploadExtensions -contains '.xml' -and $Title -eq 'Choose a CMT schema XML file' -and $RepositoryBranch -eq 'main' -and $RepositoryRoot -eq $repositoryRoot
        }
    }

    It 'skips already configured CMT tables and keeps entries unchanged when conversion fails' {
        $repositoryRoot = Join-Path $TestDrive 'cmt-existing-repo'
        New-Item -ItemType Directory -Path $repositoryRoot -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $repositoryRoot 'schema.xml') -Value @'
<entities>
  <entity name="contact" displayname="Contact" etc="2" primaryidfield="contactid" primarynamefield="fullname">
    <fields><field name="contactid" type="guid" /><field name="fullname" type="string" /></fields>
  </entity>
</entities>
'@
        Mock Read-SetupDeploymentRepositoryPath { return 'schema.xml' }
        $skipped = Invoke-SetupDataConfigurationEditor `
            -Entries @(@{ tableName = 'contact' }) `
            -RepositoryRoot $repositoryRoot `
            -HelpDocRelativePath 'docs/usage/versioning-configuration-data.md' `
            -HelpRef 'stable' `
            -InitialEditTarget ([pscustomobject]@{ Kind = 'ConvertCmtSchema' })
        $skipped.Entries.Count | Should -Be 1
        $skipped.EntriesChanged | Should -BeFalse

        $script:dataMenuSelections.Enqueue(1) # Convert from the main menu
        $script:dataMenuSelections.Enqueue(4) # Done after conversion fails
        Mock Read-SetupDeploymentRepositoryPath { return 'missing.xml' }
        $failed = Invoke-SetupDataConfigurationEditor `
            -Entries @(@{ tableName = 'contact' }) `
            -RepositoryRoot $repositoryRoot `
            -HelpDocRelativePath 'docs/usage/versioning-configuration-data.md' `
            -HelpRef 'stable'
        $failed.EntriesChanged | Should -BeFalse
        $failed.Entries.Count | Should -Be 1
    }

    It 'browses for a CMT schema XML file and rejects other file types' {
        $script:cmtSelectionQueue = [System.Collections.Generic.Queue[string]]::new()
        $script:cmtSelectionQueue.Enqueue('docs/readme.md')
        $script:cmtSelectionQueue.Enqueue('cmt/schema.xml')
        Mock Read-SetupDeploymentRepositoryPath { return $script:cmtSelectionQueue.Dequeue() }

        $selected = Read-SetupDataCmtSchemaFile `
            -RepositoryRoot $TestDrive `
            -RepositoryBranch 'main' `
            -HelpDocRelativePath 'docs/usage/versioning-configuration-data.md' `
            -HelpRef 'stable'

        $selected | Should -Be 'cmt/schema.xml'
        Should -Invoke Read-SetupDeploymentRepositoryPath -Times 2 -Exactly -ParameterFilter {
            $RequireFile -and $UploadExtensions -contains '.xml' -and $Title -eq 'Choose a CMT schema XML file' -and $RepositoryBranch -eq 'main'
        }

        Mock Read-SetupDeploymentRepositoryPath { return $null }
        Read-SetupDataCmtSchemaFile `
            -RepositoryRoot $TestDrive `
            -HelpDocRelativePath 'docs/usage/versioning-configuration-data.md' `
            -HelpRef 'stable' | Should -BeNullOrEmpty
    }
}

Describe 'Setup deployment assets and hooks' {
    BeforeAll {
        $script:assetRepoRoot = Join-Path $TestDrive 'app'
        New-Item -ItemType Directory -Path (Join-Path $script:assetRepoRoot 'scripts') -Force | Out-Null
        New-Item -ItemType Directory -Path (Join-Path $script:assetRepoRoot 'custom') -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $script:assetRepoRoot 'scripts/post.ps1') -Value 'param($Context)'
        Set-Content -LiteralPath (Join-Path $script:assetRepoRoot 'scripts/pre.ps1') -Value 'param($Context)'
    }

    It 'returns named hook dependencies from the entry detail without changing display fields' {
        $arrayDetail = ConvertTo-SetupDeploymentHookEntryDetail -Entry @{
            name      = 'seed'
            script    = 'scripts/post.ps1'
            dependsOn = @(' first ', 'first', 'hook:second')
        }
        $arrayDetail.Name | Should -Be 'seed'
        $arrayDetail.Script | Should -Be 'scripts/post.ps1'
        $arrayDetail.DependsOn | Should -Be @('first', 'hook:second')
        $arrayDetail.Error | Should -BeNullOrEmpty

        $stringDetail = ConvertTo-SetupDeploymentHookEntryDetail -Entry @{
            name      = 'seed'
            script    = 'scripts/post.ps1'
            dependsOn = 'first'
        }
        $stringDetail.DependsOn | Should -Be @('first')

        @((ConvertTo-SetupDeploymentHookEntryDetail -Entry 'scripts/post.ps1').DependsOn).Count | Should -Be 0
        @((ConvertTo-SetupDeploymentHookEntryDetail -Entry @{ path = 'scripts/post.ps1' }).DependsOn).Count | Should -Be 0
    }

    It 'loads assets and every configured hook stage, including unknown stages' {
        $config = @{
            assets = @('scripts')
            hooks  = @{ postDeploy = @('scripts/post.ps1'); futureStage = @('scripts/pre.ps1') }
        }

        $configuration = Get-SetupDeploymentAssetAndHookConfiguration -Config $config

        $configuration.Assets | Should -Be @('scripts')
        $configuration.Hooks.Keys | Should -Contain 'postDeploy'
        $configuration.Hooks.Keys | Should -Contain 'futureStage'
        $configuration.Hooks['postDeploy'] | Should -Be @('scripts/post.ps1')
    }

    It 'returns empty collections when assets and hooks are absent' {
        $configuration = Get-SetupDeploymentAssetAndHookConfiguration -Config @{}

        $configuration.Assets.Count | Should -Be 0
        $configuration.Hooks.Count | Should -Be 0
    }

    It 'accepts repository-relative paths and rejects unsafe or unsupported paths' {
        Get-SetupDeploymentRepositoryPathError -Path 'scripts/post.ps1' | Should -BeNullOrEmpty
        Get-SetupDeploymentRepositoryPathError -Path 'scripts/' | Should -BeNullOrEmpty
        Get-SetupDeploymentRepositoryPathError -Path '[alm]/custom/hook.ps1' -AllowAlmPlaceholder | Should -BeNullOrEmpty
        Get-SetupDeploymentRepositoryPathError -Path '[ALM]/custom/hook.ps1' -AllowAlmPlaceholder | Should -BeNullOrEmpty
        Get-SetupDeploymentRepositoryPathError -Path '' | Should -Match 'empty'
        Get-SetupDeploymentRepositoryPathError -Path '/etc/hook.ps1' | Should -Match 'relative'
        Get-SetupDeploymentRepositoryPathError -Path 'C:\hooks\hook.ps1' | Should -Match 'relative'
        Get-SetupDeploymentRepositoryPathError -Path '../outside.ps1' | Should -Match '\.\.'
        Get-SetupDeploymentRepositoryPathError -Path './scripts/post.ps1' | Should -Match '"\."'
        Get-SetupDeploymentRepositoryPathError -Path 'scripts//post.ps1' | Should -Match 'empty segments'
        Get-SetupDeploymentRepositoryPathError -Path 'scripts/*.ps1' | Should -Match 'wildcard'
        Get-SetupDeploymentRepositoryPathError -Path '[alm]/hook.ps1' | Should -Match 'only for hook'
        Get-SetupDeploymentRepositoryPathError -Path '[alm]' -AllowAlmPlaceholder | Should -Match 'after \[alm\]'
        Get-SetupDeploymentRepositoryPathError -Path 'scripts/[alm]/x.ps1' -AllowAlmPlaceholder | Should -Match 'first path segment'
    }

    It 'reports missing assets, missing hook files and hooks that are not packaged' {
        $configuration = [pscustomobject]@{
            Assets = @('scripts', 'missing-folder')
            Hooks  = [ordered]@{
                postDeploy = @('scripts/post.ps1', 'custom/absent.ps1')
            }
        }

        $issues = @(Get-SetupDeploymentAssetAndHookIssue -RepositoryRoot $script:assetRepoRoot -Configuration $configuration)

        ($issues | Where-Object { $_.Area -eq 'Asset' -and $_.Path -eq 'missing-folder' }).Message | Should -Match 'does not exist'
        ($issues | Where-Object { $_.Path -eq 'custom/absent.ps1' -and $_.Message -match 'does not exist' }) | Should -Not -BeNullOrEmpty
        ($issues | Where-Object { $_.Path -eq 'custom/absent.ps1' -and $_.Message -match 'not packaged' }) | Should -Not -BeNullOrEmpty
        ($issues | Where-Object { $_.Path -eq 'scripts/post.ps1' }) | Should -BeNullOrEmpty
    }

    It 'reports a hook that is not packaged even when the file exists' {
        $configuration = [pscustomobject]@{
            Assets = @('scripts/pre.ps1')
            Hooks  = [ordered]@{ preDeploy = @('scripts/post.ps1') }
        }

        $issues = @(Get-SetupDeploymentAssetAndHookIssue -RepositoryRoot $script:assetRepoRoot -Configuration $configuration)

        $issues.Count | Should -Be 1
        $issues[0].Message | Should -Match 'not packaged'
    }

    It 'treats a hook inside a configured data folder as packaged' {
        $configuration = [pscustomobject]@{
            Assets = @()
            Hooks  = [ordered]@{ postDeploy = @('data/contact/post.ps1') }
        }
        New-Item -ItemType Directory -Path (Join-Path $script:assetRepoRoot 'data/contact') -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $script:assetRepoRoot 'data/contact/post.ps1') -Value 'param($Context)'

        @(Get-SetupDeploymentAssetAndHookIssue -RepositoryRoot $script:assetRepoRoot -Configuration $configuration -DataPath @('data/contact')) | Should -BeNullOrEmpty
        $unpackaged = @(Get-SetupDeploymentAssetAndHookIssue -RepositoryRoot $script:assetRepoRoot -Configuration $configuration)
        $unpackaged[0].Message | Should -Match 'not packaged'
    }

    It 'does not require [alm] hooks to be packaged or found in the application repository' {
        $configuration = [pscustomobject]@{
            Assets = @()
            Hooks  = [ordered]@{ postExport = @('[alm]/custom-hooks/shared.ps1') }
        }

        @(Get-SetupDeploymentAssetAndHookIssue -RepositoryRoot $script:assetRepoRoot -Configuration $configuration) | Should -BeNullOrEmpty
    }

    It 'reports unknown hook stages that the runtime never invokes' {
        $configuration = [pscustomobject]@{
            Assets = @()
            Hooks  = [ordered]@{ preDeployy = @('scripts/post.ps1') }
        }

        $issues = @(Get-SetupDeploymentAssetAndHookIssue -RepositoryRoot $script:assetRepoRoot -Configuration $configuration)

        $issues.Count | Should -Be 1
        $issues[0].Severity | Should -Be 'Warning'
        $issues[0].Message | Should -Match 'Unknown hook stage'
    }

    It 'previews changed hook stages and assets, treating reordering as a change' {
        $current = [pscustomobject]@{
            Assets = @('scripts')
            Hooks  = [ordered]@{ postDeploy = @('scripts/post.ps1'); preDeploy = @('scripts/pre.ps1', 'scripts/post.ps1') }
        }
        $proposed = [pscustomobject]@{
            Assets = @('scripts', 'custom')
            Hooks  = [ordered]@{ postDeploy = @('scripts/post.ps1'); preDeploy = @('scripts/post.ps1', 'scripts/pre.ps1') }
        }

        $changes = Get-SetupDeploymentAssetAndHookChange -Current $current -Proposed $proposed

        $changes.ChangedHookStages | Should -Be @('preDeploy')
        $changes.AddedAssets | Should -Be @('custom')
        $changes.RemovedAssets.Count | Should -Be 0
        $changes.HasChanges | Should -BeTrue
    }

    It 'reports no changes for identical configurations' {
        $configuration = [pscustomobject]@{ Assets = @('scripts'); Hooks = [ordered]@{ postDeploy = @('scripts/post.ps1') } }

        $changes = Get-SetupDeploymentAssetAndHookChange -Current $configuration -Proposed $configuration

        $changes.HasChanges | Should -BeFalse
        $changes.ChangedHookStages.Count | Should -Be 0
    }

    It 'loads marked hook entries and validates them without losing the skip marker' {
        $config = @{
            assets = @('scripts')
            hooks  = @{
                postDeploy = @(
                    'scripts/post.ps1'
                    @{ path = 'scripts/pre.ps1'; skipWhenDataverseDisabled = $true }
                )
            }
        }

        $configuration = Get-SetupDeploymentAssetAndHookConfiguration -Config $config

        @($configuration.Hooks['postDeploy'])[1].path | Should -Be 'scripts/pre.ps1'
        @($configuration.Hooks['postDeploy'])[1].skipWhenDataverseDisabled | Should -BeTrue
        @(Get-SetupDeploymentAssetAndHookIssue -RepositoryRoot $script:assetRepoRoot -Configuration $configuration) | Should -BeNullOrEmpty
    }

    It 'reports malformed hook entry shapes and markers' -ForEach @(
        @{ Entry = @{ path = 'scripts/post.ps1'; requiresDataverse = $true }; Pattern = 'unsupported properties: requiresDataverse' }
        @{ Entry = @{ path = 'scripts/post.ps1'; skipWhenDataverseDisabled = 'yes' }; Pattern = 'skipWhenDataverseDisabled must be' }
        @{ Entry = @{ skipWhenDataverseDisabled = $true }; Pattern = 'non-empty path' }
        @{ Entry = 42; Pattern = 'script path string or a hashtable' }
    ) {
        $configuration = [pscustomobject]@{
            Assets = @('scripts')
            Hooks  = [ordered]@{ postDeploy = @($Entry) }
        }

        $issues = @(Get-SetupDeploymentAssetAndHookIssue -RepositoryRoot $script:assetRepoRoot -Configuration $configuration)

        $issues.Count | Should -Be 1
        $issues[0].Message | Should -Match $Pattern
    }

    It 'writes assets and hooks while preserving unrelated configuration and comments' {
        $path = Join-Path $TestDrive 'write-assets.psd1'
        Set-Content -LiteralPath $path -Value @'
@{
    # provider comment
    provider = 'GitHub'
    assets = @('old')
    hooks = @{
        postDeploy = @('old/post.ps1')
    }
    branches = @{ main = @{} }
}
'@
        $configuration = [pscustomobject]@{
            Assets = @('scripts')
            Hooks  = [ordered]@{ postDeploy = @('scripts/post.ps1'); preBuild = @('[alm]/custom-hooks/build.ps1') }
        }

        Set-AlmDeploymentAssetsAndHooksInFile -ConfigPath $path -Configuration $configuration | Should -BeTrue

        $content = Get-Content -LiteralPath $path -Raw
        $content | Should -Match '# provider comment'
        $content | Should -Match "provider = 'GitHub'"
        $content | Should -Match 'branches = '
        $written = Import-PowerShellDataFile -LiteralPath $path
        $written.assets | Should -Be @('scripts')
        $written.hooks['postDeploy'] | Should -Be @('scripts/post.ps1')
        $written.hooks['preBuild'] | Should -Be @('[alm]/custom-hooks/build.ps1')
    }

    It 'writes marked hook entries with skipWhenDataverseDisabled' {
        $path = Join-Path $TestDrive 'write-marked-hooks.psd1'
        Set-Content -LiteralPath $path -Value "@{ hooks = @{ postDeploy = @() }; assets = @() }"
        $configuration = [pscustomobject]@{
            Assets = @('scripts')
            Hooks  = [ordered]@{
                postDeploy = @(
                    'scripts/post.ps1'
                    [ordered]@{ path = 'scripts/pre.ps1'; skipWhenDataverseDisabled = $true }
                )
            }
        }

        Set-AlmDeploymentAssetsAndHooksInFile -ConfigPath $path -Configuration $configuration | Should -BeTrue

        $written = Import-PowerShellDataFile -LiteralPath $path
        $written.hooks['postDeploy'][0] | Should -Be 'scripts/post.ps1'
        $written.hooks['postDeploy'][1].path | Should -Be 'scripts/pre.ps1'
        $written.hooks['postDeploy'][1].skipWhenDataverseDisabled | Should -BeTrue
    }

    It 'does not write when WhatIf is requested' {
        $path = Join-Path $TestDrive 'whatif-assets.psd1'
        Set-Content -LiteralPath $path -Value "@{`n    provider = 'GitHub'`n}`n"
        $before = Get-FileHash -LiteralPath $path
        $configuration = [pscustomobject]@{ Assets = @('scripts'); Hooks = [ordered]@{} }

        Set-AlmDeploymentAssetsAndHooksInFile -ConfigPath $path -Configuration $configuration -WhatIf | Should -BeFalse
        (Get-FileHash -LiteralPath $path).Hash | Should -Be $before.Hash
    }

    It 'shows configured assets and hook stages in the editor menu table' {
        $configuration = [pscustomobject]@{
            Assets = @('scripts')
            Hooks  = [ordered]@{ postDeploy = @('scripts/post.ps1'); notAStage = @('scripts/pre.ps1') }
        }
        Mock Write-Section {}
        Mock Select-FromMenu {
            param($Title, $Items, $MenuSections)
            if ($Title -eq 'Configure deployment assets and hooks') {
                $script:assetEditorMenuSections = @($MenuSections)
                return [array]::IndexOf($Items, 'Done')
            }
            return $null
        }

        $result = Invoke-SetupDeploymentAssetAndHookEditor `
            -RepositoryRoot $script:assetRepoRoot `
            -Configuration $configuration `
            -HelpDocRelativePath 'docs/usage/writing-hooks.md' `
            -HelpRef 'test'

        $result.Changed | Should -BeFalse
        $script:assetEditorMenuSections[0].Columns | Should -Be @('Item', 'Configured value', 'Status')
        $script:assetEditorMenuSections[0].Rows[0].Cells | Should -Be @('Assets', 'scripts', 'Ready')
        @($script:assetEditorMenuSections[0].Rows | Where-Object { $_.Cells[0] -eq 'Hook: postDeploy' }).Count | Should -Be 1
        $unsupported = @($script:assetEditorMenuSections[1].Rows)[0]
        $unsupported.Cells[2] | Should -Be 'Unsupported'
        $unsupported.Actions[0].Name | Should -Be 'Remove'
    }

    It 'summarizes assets and hook stages for the setup map' {
        Get-SetupDeploymentAssetAndHookSummary -Configuration ([pscustomobject]@{ Assets = @(); Hooks = [ordered]@{} }) |
            Should -Be 'Not configured'
        Get-SetupDeploymentAssetAndHookSummary -Configuration ([pscustomobject]@{ Assets = @('scripts'); Hooks = [ordered]@{ postDeploy = @('scripts/post.ps1'); preBuild = @('scripts/pre.ps1') } }) |
            Should -Be '1 asset; 2 hook stages: postDeploy, preBuild'
        Get-SetupDeploymentAssetAndHookSummary -Configuration ([pscustomobject]@{ Assets = @('scripts', 'custom'); Hooks = [ordered]@{ postDeploy = @('scripts/post.ps1') } }) |
            Should -Be '2 assets; 1 hook stage: postDeploy'
    }

    It 'creates subitems for configured assets and stages with a direct add action' {
        $configuration = [pscustomobject]@{
            Assets = @('scripts')
            Hooks  = [ordered]@{ postDeploy = @('scripts/post.ps1'); notAStage = @('scripts/pre.ps1') }
        }

        $items = @(Get-SetupDeploymentAssetAndHookMenuItems -Configuration $configuration)

        $items.Count | Should -Be 4
        $items.Label | Should -Be @(
            'Assets: scripts'
            'Hook postDeploy: scripts/post.ps1'
            'Unsupported hook stage notAStage: scripts/pre.ps1'
            'Configure assets and hooks'
        )
        $items.Icon | Should -Be @('asset', 'hook', 'warning', 'plus')
        $items[1].Target.Kind | Should -Be 'Hook'
        $items[1].Target.Stage | Should -Be 'postDeploy'
        $items[3].Target.Kind | Should -Be 'Editor'
    }

    It 'offers only the add action when no assets or hooks are configured' {
        $items = @(Get-SetupDeploymentAssetAndHookMenuItems -Configuration ([pscustomobject]@{ Assets = @(); Hooks = [ordered]@{} }))

        $items.Count | Should -Be 1
        $items[0].Label | Should -Be 'Add assets or hooks'
        $items[0].Icon | Should -Be 'plus'
    }

    It 'reports a setup-map warning while asset or hook errors remain' {
        $configuration = [pscustomobject]@{
            Assets = @('missing-folder')
            Hooks  = [ordered]@{}
        }

        $warning = Get-SetupDeploymentAssetAndHookWarning `
            -Configuration $configuration `
            -RepositoryRoot $script:assetRepoRoot

        $warning | Should -Match 'Fix 1 asset or hook issue'
        $warning | Should -Match 'does not exist'
        Get-SetupDeploymentAssetAndHookWarning `
            -Configuration ([pscustomobject]@{ Assets = @('scripts'); Hooks = [ordered]@{} }) `
            -RepositoryRoot $script:assetRepoRoot | Should -BeNullOrEmpty
    }

    It 'accepts a shared [alm] hook path after validation' {
        Mock Select-FromMenu { 1 } # Use a shared [alm] script
        Mock Read-TextWithDefault { '[alm]/custom-hooks/shared.ps1' }

        Read-SetupDeploymentHookScriptPath `
            -Stage 'postDeploy' `
            -RepositoryRoot $script:assetRepoRoot `
            -HelpDocRelativePath 'docs/usage/writing-hooks.md' `
            -HelpRef 'test' | Should -Be '[alm]/custom-hooks/shared.ps1'
        Should -Invoke Read-TextWithDefault -Times 1 -Exactly -ParameterFilter {
            [string]::IsNullOrEmpty($DefaultValue)
        }
    }

    It 'rejects an invalid shared [alm] path and asks again' {
        Mock Select-FromMenu { 1 } # Use a shared [alm] script
        $script:assetPathQueue = [System.Collections.Generic.Queue[string]]::new()
        $script:assetPathQueue.Enqueue('../outside.ps1')
        $script:assetPathQueue.Enqueue('[alm]/custom-hooks/shared.ps1')
        Mock Read-TextWithDefault { $script:assetPathQueue.Dequeue() }

        Read-SetupDeploymentHookScriptPath `
            -Stage 'postDeploy' `
            -RepositoryRoot $script:assetRepoRoot `
            -HelpDocRelativePath 'docs/usage/writing-hooks.md' `
            -HelpRef 'test' | Should -Be '[alm]/custom-hooks/shared.ps1'
    }

    It 'edits assets and a hook stage through the menus and reports the change' {
        $stages = @(Get-SetupDeploymentHookStageName)
        $postIndex = 1 + $stages.IndexOf('postDeploy')
        $doneIndex = 1 + $stages.Count
        $script:assetMenuQueue = [System.Collections.Generic.Queue[object]]::new()
        # Assets Add > Back; postDeploy Add > Back; Done.
        foreach ($choice in @(0, 0, 3, $postIndex, 0, 3, $doneIndex)) { $script:assetMenuQueue.Enqueue($choice) }
        Mock Write-Section {}
        Mock Select-FromMenu { $script:assetMenuQueue.Dequeue() }
        Mock Read-SetupDeploymentRepositoryPath { 'scripts' }
        Mock Read-SetupDeploymentHookScriptPath { 'scripts/post.ps1' }
        $configuration = [pscustomobject]@{ Assets = @(); Hooks = [ordered]@{} }

        $result = Invoke-SetupDeploymentAssetAndHookEditor `
            -RepositoryRoot $script:assetRepoRoot `
            -Configuration $configuration `
            -HelpDocRelativePath 'docs/usage/writing-hooks.md' `
            -HelpRef 'test'

        $result.Changed | Should -BeTrue
        $result.Configuration.Assets | Should -Be @('scripts')
        $result.Configuration.Hooks['postDeploy'] | Should -Be @('scripts/post.ps1')
        $result.Issues.Count | Should -Be 0
        $configuration.Assets.Count | Should -Be 0
    }

    It 'opens the asset menu directly from a setup-map subitem' {
        Mock Write-Section {}
        $script:assetMenuQueue = [System.Collections.Generic.Queue[object]]::new()
        $script:assetMenuQueue.Enqueue(0) # Add an asset
        Mock Select-FromMenu { $script:assetMenuQueue.Dequeue() }
        Mock Read-SetupDeploymentRepositoryPath { 'scripts' }
        $configuration = [pscustomobject]@{ Assets = @(); Hooks = [ordered]@{} }

        $result = Invoke-SetupDeploymentAssetAndHookEditor `
            -RepositoryRoot $script:assetRepoRoot `
            -Configuration $configuration `
            -HelpDocRelativePath 'docs/usage/writing-hooks.md' `
            -HelpRef 'test' `
            -InitialEditTarget ([pscustomobject]@{ Kind = 'Assets' })

        $result.Configuration.Assets | Should -Be @('scripts')
    }

    It 'reorders hook scripts from the stage menu' {
        $stages = @(Get-SetupDeploymentHookStageName)
        $postIndex = 1 + $stages.IndexOf('postDeploy')
        $doneIndex = 1 + $stages.Count
        $script:assetMenuQueue = [System.Collections.Generic.Queue[object]]::new()
        # postDeploy > select the first script > Move down > Back > Done.
        foreach ($choice in @($postIndex, 1, 1, 4, $doneIndex)) { $script:assetMenuQueue.Enqueue($choice) }
        Mock Write-Section {}
        Mock Select-FromMenu { $script:assetMenuQueue.Dequeue() }
        $configuration = [pscustomobject]@{
            Assets = @()
            Hooks  = [ordered]@{ postDeploy = @('scripts/post.ps1', 'scripts/pre.ps1') }
        }

        $result = Invoke-SetupDeploymentAssetAndHookEditor `
            -RepositoryRoot $script:assetRepoRoot `
            -Configuration $configuration `
            -HelpDocRelativePath 'docs/usage/writing-hooks.md' `
            -HelpRef 'test'

        $result.Configuration.Hooks['postDeploy'] | Should -Be @('scripts/pre.ps1', 'scripts/post.ps1')
        $result.Changed | Should -BeTrue
    }

    It 'removes unsupported hook stages that the runtime never invokes' {
        $stages = @(Get-SetupDeploymentHookStageName)
        $unsupportedIndex = 1 + $stages.Count
        $doneIndex = 1 + $stages.Count
        $script:assetMenuQueue = [System.Collections.Generic.Queue[object]]::new()
        # Remove the unsupported stage directly from its table row, then choose Done.
        $script:assetMenuQueue.Enqueue(@{ Kind = 'RowAction'; Index = $unsupportedIndex; Action = 'Remove' })
        $script:assetMenuQueue.Enqueue($doneIndex)
        Mock Write-Section {}
        Mock Select-FromMenu { $script:assetMenuQueue.Dequeue() }
        Mock Read-YesNo { $true }
        $configuration = [pscustomobject]@{
            Assets = @()
            Hooks  = [ordered]@{ notAStage = @('scripts/pre.ps1') }
        }

        $result = Invoke-SetupDeploymentAssetAndHookEditor `
            -RepositoryRoot $script:assetRepoRoot `
            -Configuration $configuration `
            -HelpDocRelativePath 'docs/usage/writing-hooks.md' `
            -HelpRef 'test'

        $result.Configuration.Hooks.Contains('notAStage') | Should -BeFalse
        $result.Changed | Should -BeTrue
    }

    It 'reopens the repository browser after an invalid or non-file selection' {
        $script:assetPathQueue = [System.Collections.Generic.Queue[string]]::new()
        $script:assetPathQueue.Enqueue('')
        $script:assetPathQueue.Enqueue('scripts')
        $script:assetPathQueue.Enqueue('scripts/post.ps1')
        Mock Select-SetupRepositoryPath { $script:assetPathQueue.Dequeue() }

        Read-SetupDeploymentRepositoryPath `
            -RepositoryRoot $script:assetRepoRoot `
            -Title 'Choose a hook script' `
            -RequireFile `
            -HelpDocRelativePath 'docs/usage/writing-hooks.md' `
            -HelpRef 'test' | Should -Be 'scripts/post.ps1'
    }

    It 'accepts a folder when a file is not required' {
        Mock Select-SetupRepositoryPath { 'scripts' }

        Read-SetupDeploymentRepositoryPath `
            -RepositoryRoot $script:assetRepoRoot `
            -Title 'Choose an asset' `
            -HelpDocRelativePath 'docs/usage/writing-hooks.md' `
            -HelpRef 'test' | Should -Be 'scripts'
    }

    It 'toggles skipWhenDataverseDisabled from the hook stage script menu and shows it in the table' {
        $script:assetMenuQueue = [System.Collections.Generic.Queue[object]]::new()
        $script:assetMenuQueue.Enqueue(1) # Select the configured script row
        $script:assetMenuQueue.Enqueue(1) # Skip when Dataverse is disabled (after Edit)
        $script:assetMenuQueue.Enqueue(3) # Back
        $script:capturedStageMenuSections = $null
        Mock Write-Section {}
        Mock Select-FromMenu {
            if ($Title -eq 'Hook stage: postDeploy' -and $null -eq $script:capturedStageMenuSections) {
                $script:capturedStageMenuSections = @($MenuSections)
            }
            $script:assetMenuQueue.Dequeue()
        }
        $configuration = [pscustomobject]@{
            Assets = @()
            Hooks  = [ordered]@{ postDeploy = @('scripts/post.ps1') }
        }

        Invoke-SetupDeploymentHookStageMenu `
            -Stage 'postDeploy' `
            -RepositoryRoot $script:assetRepoRoot `
            -Configuration $configuration `
            -HelpDocRelativePath 'docs/usage/writing-hooks.md' `
            -HelpRef 'test'

        $script:capturedStageMenuSections[1].Columns | Should -Be @('Repository path', 'Skipped without Dataverse')
        $script:capturedStageMenuSections[1].Rows[0].Cells[1] | Should -Be 'No'
        $configuration.Hooks['postDeploy'][0].path | Should -Be 'scripts/post.ps1'
        $configuration.Hooks['postDeploy'][0].skipWhenDataverseDisabled | Should -BeTrue

        $script:assetMenuQueue.Enqueue(1) # Select the script row
        $script:assetMenuQueue.Enqueue(1) # Run when Dataverse is disabled (after Edit)
        $script:assetMenuQueue.Enqueue(3) # Back
        Invoke-SetupDeploymentHookStageMenu `
            -Stage 'postDeploy' `
            -RepositoryRoot $script:assetRepoRoot `
            -Configuration $configuration `
            -HelpDocRelativePath 'docs/usage/writing-hooks.md' `
            -HelpRef 'test'

        $configuration.Hooks['postDeploy'][0] | Should -Be 'scripts/post.ps1'
    }

    It 'removes and clears assets after confirmation' {
        $script:assetMenuQueue = [System.Collections.Generic.Queue[object]]::new()
        $script:assetMenuQueue.Enqueue(@{ Kind = 'RowAction'; Index = 1; Action = 'Remove' })
        $script:assetMenuQueue.Enqueue(3) # Back
        Mock Select-FromMenu { $script:assetMenuQueue.Dequeue() }
        Mock Read-YesNo { $true }
        $configuration = [pscustomobject]@{ Assets = @('scripts', 'custom'); Hooks = [ordered]@{} }

        Invoke-SetupDeploymentAssetsMenu `
            -RepositoryRoot $script:assetRepoRoot `
            -Configuration $configuration `
            -HelpDocRelativePath 'docs/usage/writing-hooks.md' `
            -HelpRef 'test'

        $configuration.Assets | Should -Be @('custom')
    }

    It 'removes and clears hook scripts after confirmation' {
        $script:assetMenuQueue = [System.Collections.Generic.Queue[object]]::new()
        $script:assetMenuQueue.Enqueue(@{ Kind = 'RowAction'; Index = 1; Action = 'Remove' })
        $script:assetMenuQueue.Enqueue(3) # Back with one script remaining
        Mock Select-FromMenu { $script:assetMenuQueue.Dequeue() }
        Mock Read-YesNo { $true }
        $configuration = [pscustomobject]@{
            Assets = @()
            Hooks  = [ordered]@{ postDeploy = @('scripts/post.ps1', 'scripts/pre.ps1') }
        }

        Invoke-SetupDeploymentHookStageMenu `
            -Stage 'postDeploy' `
            -RepositoryRoot $script:assetRepoRoot `
            -Configuration $configuration `
            -HelpDocRelativePath 'docs/usage/writing-hooks.md' `
            -HelpRef 'test'

        $configuration.Hooks['postDeploy'] | Should -Be @('scripts/pre.ps1')

        $script:assetMenuQueue.Enqueue(2) # Clear all scripts
        $script:assetMenuQueue.Enqueue(1) # Back
        Invoke-SetupDeploymentHookStageMenu `
            -Stage 'postDeploy' `
            -RepositoryRoot $script:assetRepoRoot `
            -Configuration $configuration `
            -HelpDocRelativePath 'docs/usage/writing-hooks.md' `
            -HelpRef 'test'

        $configuration.Hooks.Contains('postDeploy') | Should -BeFalse
    }

    It 'returns null when the editor is cancelled' {
        Mock Write-Section {}
        Mock Select-FromMenu { $null }
        $configuration = [pscustomobject]@{ Assets = @(); Hooks = [ordered]@{} }

        Invoke-SetupDeploymentAssetAndHookEditor `
            -RepositoryRoot $script:assetRepoRoot `
            -Configuration $configuration `
            -HelpDocRelativePath 'docs/usage/writing-hooks.md' `
            -HelpRef 'test' | Should -BeNullOrEmpty
    }
}

Describe 'Setup runtime dependencies' {
    BeforeAll {
        # Install the shared fake explicitly so these table tests do not depend on an
        # earlier suite having loaded it.
        . (Join-Path $PSScriptRoot 'helpers/SpectreTestTypes.ps1')
        Add-TestSpectreType
        function Get-SetupRuntimeDependencyTestDefaultsFile {
            param([Parameter(Mandatory)][string]$Path)
            Set-Content -LiteralPath $Path -Value @'
@{
    scriptDependencies = @{
        'Rnwood.Dataverse.Data.PowerShell' = '4.1.1'
        'Az.Accounts' = '5.5.5'
    }
    pacCliVersion = '2.17.1'
    nugetDependencies = @{
        DotLiquid = '2.3.260'
    }
    nodeVersion = '26'
}
'@ -NoNewline
            return $Path
        }
    }

    BeforeEach {
        Mock Initialize-SpectreConsole {}
        Mock Write-Section {}
        $script:runtimeMenuAnswers = [System.Collections.Generic.Queue[object]]::new()
        $script:runtimeTextAnswers = [System.Collections.Generic.Queue[string]]::new()
        $script:runtimeMenuItems = @()
        Mock Select-FromMenu {
            if ($script:runtimeMenuAnswers.Count -eq 0) { throw "Unexpected menu: $Title" }
            $script:runtimeMenuItems = @($Items)
            $answer = $script:runtimeMenuAnswers.Dequeue()
            if ($answer -is [scriptblock]) { $answer = & $answer $Items }
            if ($answer -is [System.Collections.IDictionary] -and $answer.Contains('Kind')) {
                return [pscustomobject]$answer
            }
            $index = [array]::IndexOf($Items, $answer)
            if ($index -lt 0) { throw "Unavailable answer '$answer' in '$Title': $($Items -join ', ')" }
            $index
        }
        Mock Read-TextWithDefault {
            if ($script:runtimeTextAnswers.Count -eq 0) { throw "Unexpected text prompt: $Prompt" }
            $script:runtimeTextAnswers.Dequeue()
        }
        Mock Read-YesNo { $true }
        $script:runtimeDefaultsPath = Get-SetupRuntimeDependencyTestDefaultsFile -Path (Join-Path $TestDrive ([guid]::NewGuid().ToString('N') + '.psd1'))
        $script:runtimeDefaults = Get-SetupRuntimeDependencyDefaults -Path $script:runtimeDefaultsPath
    }

    It 'reads shared versions and dependency maps' {
        $script:runtimeDefaults.IsAvailable | Should -BeTrue
        $script:runtimeDefaults.PacCliVersion | Should -Be '2.17.1'
        $script:runtimeDefaults.NodeVersion | Should -Be '26'
        $script:runtimeDefaults.ScriptDependencies['Rnwood.Dataverse.Data.PowerShell'] | Should -Be '4.1.1'
        $script:runtimeDefaults.ScriptDependencies['Az.Accounts'] | Should -Be '5.5.5'
        $script:runtimeDefaults.NuGetDependencies['DotLiquid'] | Should -Be '2.3.260'
    }

    It 'reports unavailable shared defaults without failing the setup menu' {
        $defaults = Get-SetupRuntimeDependencyDefaults -Path (Join-Path $TestDrive 'missing-defaults.psd1')

        $defaults.IsAvailable | Should -BeFalse
        $defaults.PacCliVersion | Should -Be ''
        @($defaults.ScriptDependencies.Keys).Count | Should -Be 0
        $issue = @(Get-SetupRuntimeDependencyIssue -Configuration (Get-SetupRuntimeDependencyConfiguration -Config @{}) -Defaults $defaults)
        @($issue | Where-Object Key -eq 'sharedDefaults').Count | Should -Be 1
    }

    It 'reads explicit application values only and preserves map order' {
        $configuration = Get-SetupRuntimeDependencyConfiguration -Config @{
            pacCliVersion = ''
            nodeVersion = '22'
            scriptDependencies = [ordered]@{ 'Z.Module' = '2.0.0'; 'A.Module' = '1.0.0' }
            nugetDependencies = @{ 'Some.Package' = '9.9.9' }
            unrelated = 'keep'
        }

        $configuration.PacCliVersion | Should -Be ''
        $configuration.NodeVersion | Should -Be '22'
        @($configuration.ScriptDependencies.Keys) | Should -Be @('Z.Module', 'A.Module')
        $configuration.NuGetDependencies['Some.Package'] | Should -Be '9.9.9'
    }

    It 'records dependency values that are not hashtables' {
        $configuration = Get-SetupRuntimeDependencyConfiguration -Config @{
            scriptDependencies = 'not-a-map'
            nugetDependencies = @('a')
        }

        $configuration.ScriptDependenciesShapeError | Should -Match 'hashtable'
        $configuration.NuGetDependenciesShapeError | Should -Match 'hashtable'
        $errors = @(Get-SetupRuntimeDependencyIssue -Configuration $configuration -Defaults $script:runtimeDefaults | Where-Object Severity -eq 'Error')
        $errors.Count | Should -Be 2
    }

    It 'validates <Kind> selector <Value>' -ForEach @(
        @{ Kind = 'PacCliVersion'; Value = ''; Valid = $true }
        @{ Kind = 'PacCliVersion'; Value = 'prerelease'; Valid = $true }
        @{ Kind = 'PacCliVersion'; Value = '2.17.1'; Valid = $true }
        @{ Kind = 'PacCliVersion'; Value = '2.17.1-preview.1'; Valid = $true }
        @{ Kind = 'PacCliVersion'; Value = '2.16'; Valid = $false }
        @{ Kind = 'PacCliVersion'; Value = 'latest'; Valid = $false }
        @{ Kind = 'NodeVersion'; Value = '26'; Valid = $true }
        @{ Kind = 'NodeVersion'; Value = '26.3.1'; Valid = $true }
        @{ Kind = 'NodeVersion'; Value = '26.3'; Valid = $false }
        @{ Kind = 'NodeVersion'; Value = 'v26'; Valid = $true }
        @{ Kind = 'ScriptDependency'; Value = ''; Valid = $true }
        @{ Kind = 'ScriptDependency'; Value = 'prerelease'; Valid = $true }
        @{ Kind = 'ScriptDependency'; Value = '1.2.3'; Valid = $true }
        @{ Kind = 'ScriptDependency'; Value = '1.2.3-beta.1'; Valid = $true }
        @{ Kind = 'ScriptDependency'; Value = '1.*'; Valid = $false }
        @{ Kind = 'ScriptDependency'; Value = '1.2.3 - 2.0.0'; Valid = $false }
        @{ Kind = 'NuGetDependency'; Value = '2.3.260'; Valid = $true }
        @{ Kind = 'NuGetDependency'; Value = '2.3.260+build.1'; Valid = $true }
        @{ Kind = 'NuGetDependency'; Value = '[2.3.260]'; Valid = $false }
        @{ Kind = 'NuGetDependency'; Value = 'latest'; Valid = $false }
    ) {
        $errorText = Get-SetupRuntimeDependencyVersionError -Kind $Kind -Value $Value
        if ($Valid) {
            $errorText | Should -BeNullOrEmpty
        }
        else {
            $errorText | Should -Not -BeNullOrEmpty
        }
    }

    It 'rejects a shared module below the bundled minimum' {
        $configuration = Get-SetupRuntimeDependencyConfiguration -Config @{
            scriptDependencies = @{ 'Rnwood.Dataverse.Data.PowerShell' = '4.0.0' }
        }

        $errors = @(Get-SetupRuntimeDependencyIssue -Configuration $configuration -Defaults $script:runtimeDefaults | Where-Object Severity -eq 'Error')
        $errors.Count | Should -Be 1
        $errors[0].Key | Should -Be 'scriptDependencies'
        $errors[0].Message | Should -Match 'lower than the shared minimum'
        { Assert-SetupRuntimeDependencyConfiguration -Configuration $configuration -Defaults $script:runtimeDefaults } |
            Should -Throw '*lower than the shared minimum*'
    }

    It 'accepts the shared minimum or a higher module version' {
        foreach ($version in @('4.1.1', '4.2.0', '5.0.0-preview.1')) {
            $configuration = Get-SetupRuntimeDependencyConfiguration -Config @{
                scriptDependencies = @{ 'Rnwood.Dataverse.Data.PowerShell' = $version }
            }
            @(Get-SetupRuntimeDependencyIssue -Configuration $configuration -Defaults $script:runtimeDefaults | Where-Object Severity -eq 'Error').Count |
                Should -Be 0
        }
    }

    It 'warns about lock files, caches and modules outside the shared defaults' {
        $configuration = Get-SetupRuntimeDependencyConfiguration -Config @{
            pacCliVersion = '2.15.0'
            nodeVersion = '22'
            scriptDependencies = @{ 'Custom.Module' = '1.0.0' }
            nugetDependencies = @{ 'Custom.Package' = '1.0.0' }
        }

        $warnings = @(Get-SetupRuntimeDependencyIssue -Configuration $configuration -Defaults $script:runtimeDefaults | Where-Object Severity -eq 'Warning')
        $warningText = $warnings.Message -join ' '
        $warningText | Should -Match 'scriptDependencies.lock.json'
        $warningText | Should -Match 'cache'
        $warningText | Should -Match 'is not in the shared defaults'
        @($warnings | Where-Object Code -eq 'ALM-003').Count | Should -Be $warnings.Count
        Get-SetupRuntimeDependencyWarning -Configuration $configuration -Defaults $script:runtimeDefaults |
            Should -Match 'Review .*runtime dependency warning\(s\): PAC CLI is set to'

        $suppressedConfiguration = Get-SetupRuntimeDependencyConfiguration -Config @{
            pacCliVersion = '2.15.0'
            nodeVersion = '22'
            scriptDependencies = @{ 'Custom.Module' = '1.0.0' }
            nugetDependencies = @{ 'Custom.Package' = '1.0.0' }
        }
        @(Get-SetupRuntimeDependencyIssue -Configuration $suppressedConfiguration -Defaults $script:runtimeDefaults -Suppressions @(
                @{ id = 'ALM-003'; scope = 'global'; reason = 'Reviewed database override.' }
            ) | Where-Object Severity -eq 'Warning').Count | Should -Be 0
        Get-SetupRuntimeDependencyWarning -Configuration $suppressedConfiguration -Defaults $script:runtimeDefaults -Suppressions @(
            @{ id = 'ALM-003'; scope = 'global'; reason = 'Reviewed database override.' }
        ) | Should -Be ''
    }

    It 'rejects invalid NuGet identifiers and versions' {
        $configuration = Get-SetupRuntimeDependencyConfiguration -Config @{
            nugetDependencies = [ordered]@{
                'bad package' = '1.0.0'
                'Good.Package' = 'not-a-version'
            }
        }

        $errors = @(Get-SetupRuntimeDependencyIssue -Configuration $configuration -Defaults $script:runtimeDefaults | Where-Object Severity -eq 'Error')
        $errors.Count | Should -Be 2
        ($errors.Message -join ' ') | Should -Match 'must start with a letter or digit'
        ($errors.Message -join ' ') | Should -Match 'exact version'
    }

    It 'reports the first dependency error for the setup map warning' {
        $configuration = Get-SetupRuntimeDependencyConfiguration -Config @{ pacCliVersion = 'latest' }

        Get-SetupRuntimeDependencyWarning -Configuration $configuration -Defaults $script:runtimeDefaults |
            Should -Match 'Fix 1 runtime dependency issue'
        Get-SetupRuntimeDependencyWarning -Configuration (Get-SetupRuntimeDependencyConfiguration -Config @{}) -Defaults $script:runtimeDefaults |
            Should -Be ''
    }

    It 'summarizes shared and explicit dependency values' {
        $shared = Get-SetupRuntimeDependencyConfiguration -Config @{}
        Get-SetupRuntimeDependencyStepSummary -Item PacCliVersion -Configuration $shared -Defaults $script:runtimeDefaults |
            Should -Be 'Shared default (2.17.1)'
        Get-SetupRuntimeDependencyStepSummary -Item NodeVersion -Configuration $shared -Defaults $script:runtimeDefaults |
            Should -Be 'Shared default (26)'
        Get-SetupRuntimeDependencyStepSummary -Item ScriptDependencies -Configuration $shared -Defaults $script:runtimeDefaults |
            Should -Be '2 shared module(s)'
        Get-SetupRuntimeDependencyStepSummary -Item NuGetDependencies -Configuration $shared -Defaults $script:runtimeDefaults |
            Should -Be '1 shared package(s)'

        $explicit = Get-SetupRuntimeDependencyConfiguration -Config @{
            pacCliVersion = ''
            nodeVersion = '22'
            scriptDependencies = @{ 'A.Module' = '1.0.0'; 'B.Module' = '2.0.0' }
            nugetDependencies = @{ 'A.Package' = '3.0.0' }
        }
        Get-SetupRuntimeDependencyStepSummary -Item PacCliVersion -Configuration $explicit -Defaults $script:runtimeDefaults |
            Should -Be 'latest stable'
        Get-SetupRuntimeDependencyStepSummary -Item NodeVersion -Configuration $explicit -Defaults $script:runtimeDefaults |
            Should -Be '22'
        $scriptSummary = Get-SetupRuntimeDependencyStepSummary -Item ScriptDependencies -Configuration $explicit -Defaults $script:runtimeDefaults
        $scriptSummary | Should -Match 'A\.Module = 1\.0\.0'
        $scriptSummary | Should -Match 'B\.Module = 2\.0\.0'
        Get-SetupRuntimeDependencySummary -Configuration $explicit -Defaults $script:runtimeDefaults |
            Should -Match 'PAC CLI: latest stable; Node.js: 22; Azure CLI: shared default; Bicep CLI: shared default; Terraform CLI: shared default; Modules: 2 overrides; NuGet: 1 override'
    }

    It 'copies a dependency configuration and detects every change' {
        $original = Get-SetupRuntimeDependencyConfiguration -Config @{
            pacCliVersion = '2.17.1'
            nodeVersion = '26'
            scriptDependencies = [ordered]@{ 'A.Module' = '1.0.0'; 'B.Module' = '2.0.0' }
            nugetDependencies = @{ 'A.Package' = '3.0.0' }
        }
        $copy = Copy-SetupRuntimeDependencyConfiguration -Configuration $original

        Test-SetupRuntimeDependencyEqual -Original $original -Proposed $copy | Should -BeTrue
        $copy.PacCliVersion = '2.15.0'
        Test-SetupRuntimeDependencyEqual -Original $original -Proposed $copy | Should -BeFalse
        $copy = Copy-SetupRuntimeDependencyConfiguration -Configuration $original
        $copy.ScriptDependencies['A.Module'] = '1.0.1'
        Test-SetupRuntimeDependencyEqual -Original $original -Proposed $copy | Should -BeFalse
        $copy = Copy-SetupRuntimeDependencyConfiguration -Configuration $original
        $copy.NuGetDependencies.Clear()
        $copy.NuGetDependencies['A.Package'] = '3.0.0'
        Test-SetupRuntimeDependencyEqual -Original $original -Proposed $copy | Should -BeTrue
        $copy.NuGetDependencies.Remove('A.Package')
        Test-SetupRuntimeDependencyEqual -Original $original -Proposed $copy | Should -BeFalse

        # Unset means inherit and an explicit empty string means latest stable.
        $inherited = Get-SetupRuntimeDependencyConfiguration -Config @{}
        $latestStable = Copy-SetupRuntimeDependencyConfiguration -Configuration $inherited
        $latestStable.PacCliVersion = ''
        $latestStable.NodeVersion = ''
        Test-SetupRuntimeDependencyEqual -Original $inherited -Proposed $latestStable | Should -BeFalse
        Test-SetupRuntimeDependencyEqual -Original $latestStable -Proposed $inherited | Should -BeFalse
    }

    It 'edits and resets the PAC CLI version' {
        $configuration = Get-SetupRuntimeDependencyConfiguration -Config @{}
        foreach ($answer in @('Set exact version', 'Reset to shared default', 'Use latest stable (empty)', 'Use latest prerelease', 'Back to advanced settings')) {
            $script:runtimeMenuAnswers.Enqueue($answer)
        }
        foreach ($answer in @('2.15.0')) { $script:runtimeTextAnswers.Enqueue($answer) }

        [void](Invoke-SetupRuntimeDependencyEditor -Item PacCliVersion -Configuration $configuration -Defaults $script:runtimeDefaults)
        $configuration.PacCliVersion | Should -Be 'prerelease'

        $script:runtimeMenuAnswers.Enqueue('Reset to shared default')
        $script:runtimeMenuAnswers.Enqueue('Back to advanced settings')
        [void](Invoke-SetupRuntimeDependencyEditor -Item PacCliVersion -Configuration $configuration -Defaults $script:runtimeDefaults)
        $configuration.PacCliVersion | Should -BeNullOrEmpty
        $script:runtimeMenuAnswers.Count | Should -Be 0
        $script:runtimeTextAnswers.Count | Should -Be 0
    }

    It 'returns from a dependency editor without unwinding the wizard' {
        # Select-FromMenu treats a literal 'Back' item as wizard navigation and throws
        # before the step action can compare the edited state, so every nested editor
        # needs its own label.
        $configuration = Get-SetupRuntimeDependencyConfiguration -Config @{}
        $script:runtimeMenuAnswers.Enqueue('Back to advanced settings')

        $result = Invoke-SetupRuntimeDependencyEditor -Item NodeVersion -Configuration $configuration -Defaults $script:runtimeDefaults

        [object]::ReferenceEquals($result, $configuration) | Should -BeTrue
        $script:runtimeMenuItems | Should -Contain 'Back to advanced settings'
        $script:runtimeMenuItems | Should -Not -Contain 'Back'
        $script:runtimeMenuAnswers.Count | Should -Be 0
    }

    It 'records an edit made before the nested editor navigates back' {
        $state = [pscustomobject]@{
            RuntimeDependencies        = Get-SetupRuntimeDependencyConfiguration -Config @{}
            RuntimeDependencyDefaults  = $script:runtimeDefaults
            RuntimeDependenciesChanged = $false
        }
        Set-Variable -Name SetupCommandBindingOverrides -Scope Global -Value @{
            'Invoke-SetupRuntimeDependencyEditor' = {
                param($Item, $Configuration, $Defaults, $HelpDocRelativePath, $HelpRef)
                $null = @($Item, $Defaults, $HelpDocRelativePath, $HelpRef)
                $Configuration.NodeVersion = '22'
                throw [System.InvalidOperationException]::new('__ALM4DATAVERSE_WIZARD_BACK__')
            }
        }
        try {
            $step = New-SetupRuntimeDependencyWizardStep -Item NodeVersion -Name 'Node.js version' -WizardState $state
            { & $step.Action } | Should -Throw
        }
        finally {
            Remove-Variable -Name SetupCommandBindingOverrides -Scope Global -ErrorAction SilentlyContinue
        }

        # The editor mutates the shared state in place, so the step must still mark the
        # edit as changed even though the back marker stopped the normal return path.
        $state.RuntimeDependencies.NodeVersion | Should -Be '22'
        $state.RuntimeDependenciesChanged | Should -BeTrue
    }

    It 'keeps the PAC CLI version when an exact version is invalid' {
        $configuration = Get-SetupRuntimeDependencyConfiguration -Config @{ pacCliVersion = '2.17.1' }
        foreach ($answer in @('Set exact version', 'Back to advanced settings')) { $script:runtimeMenuAnswers.Enqueue($answer) }
        $script:runtimeTextAnswers.Enqueue('not-a-version')

        [void](Invoke-SetupRuntimeDependencyEditor -Item PacCliVersion -Configuration $configuration -Defaults $script:runtimeDefaults)

        $configuration.PacCliVersion | Should -Be '2.17.1'
        $script:runtimeMenuAnswers.Count | Should -Be 0
        $script:runtimeTextAnswers.Count | Should -Be 0
    }

    It 'normalizes and resets the Node.js version' {
        $configuration = Get-SetupRuntimeDependencyConfiguration -Config @{}
        foreach ($answer in @('Set version', 'Reset to shared default', 'Back to advanced settings')) { $script:runtimeMenuAnswers.Enqueue($answer) }
        $script:runtimeTextAnswers.Enqueue('v22.14.0')

        [void](Invoke-SetupRuntimeDependencyEditor -Item NodeVersion -Configuration $configuration -Defaults $script:runtimeDefaults)
        $configuration.NodeVersion | Should -BeNullOrEmpty
        $script:runtimeMenuAnswers.Count | Should -Be 0
        $script:runtimeTextAnswers.Count | Should -Be 0
    }

    It 'keeps the Node.js version when a major or exact version is invalid' {
        $configuration = Get-SetupRuntimeDependencyConfiguration -Config @{ nodeVersion = '26' }
        foreach ($answer in @('Set version', 'Back to advanced settings')) { $script:runtimeMenuAnswers.Enqueue($answer) }
        $script:runtimeTextAnswers.Enqueue('22.1')

        [void](Invoke-SetupRuntimeDependencyEditor -Item NodeVersion -Configuration $configuration -Defaults $script:runtimeDefaults)

        $configuration.NodeVersion | Should -Be '26'
    }

    It 'adds, updates and removes PowerShell module overrides' {
        $configuration = Get-SetupRuntimeDependencyConfiguration -Config @{
            scriptDependencies = [ordered]@{ 'A.Module' = '1.0.0' }
        }
        $editModule = { param($items) @($items | Where-Object { $_ -like 'A.Module =*' })[0] }
        foreach ($answer in @(
                'Add or update a module'
                $editModule
                'Edit version'
                'Add or update a module'
                @{ Kind = 'RowAction'; Index = 1; Action = 'Remove' }
                'Back to advanced settings'
            )) { $script:runtimeMenuAnswers.Enqueue($answer) }
        # First add B, then update A above the shared defaults, then try an invalid
        # version for the shared module so the previous value is retained.
        foreach ($answer in @('B.Module', '2.0.0', '1.5.0', 'Rnwood.Dataverse.Data.PowerShell', '4.0.0')) {
            $script:runtimeTextAnswers.Enqueue($answer)
        }

        [void](Invoke-SetupRuntimeDependencyEditor -Item ScriptDependencies -Configuration $configuration -Defaults $script:runtimeDefaults)

        @($configuration.ScriptDependencies.Keys) | Should -Be @('B.Module')
        $configuration.ScriptDependencies['B.Module'] | Should -Be '2.0.0'
        $configuration.ScriptDependencies.Contains('Rnwood.Dataverse.Data.PowerShell') | Should -BeFalse
        $script:runtimeMenuAnswers.Count | Should -Be 0
        $script:runtimeTextAnswers.Count | Should -Be 0
    }

    It 'preserves shared module entries that are not overridden' {
        $configuration = Get-SetupRuntimeDependencyConfiguration -Config @{}
        $script:runtimeMenuAnswers.Enqueue('Add or update a module')
        $script:runtimeMenuAnswers.Enqueue('Back to advanced settings')
        $script:runtimeTextAnswers.Enqueue('PnP.PowerShell')
        $script:runtimeTextAnswers.Enqueue('1.12.0')

        [void](Invoke-SetupRuntimeDependencyEditor -Item ScriptDependencies -Configuration $configuration -Defaults $script:runtimeDefaults)

        $configuration.ScriptDependencies['PnP.PowerShell'] | Should -Be '1.12.0'
        @($configuration.ScriptDependencies.Keys).Count | Should -Be 1
        { Set-AlmConfigRuntimeDependenciesInFile -ConfigPath (Join-Path $TestDrive 'unused.psd1') -Configuration $configuration -Defaults $script:runtimeDefaults -WhatIf } |
            Should -Not -Throw
    }

    It 'resets every module override after confirmation' {
        $configuration = Get-SetupRuntimeDependencyConfiguration -Config @{
            scriptDependencies = @{ 'A.Module' = '1.0.0'; 'B.Module' = '2.0.0' }
        }
        $script:runtimeMenuAnswers.Enqueue('Reset module overrides to shared defaults')
        $script:runtimeMenuAnswers.Enqueue('Back to advanced settings')

        [void](Invoke-SetupRuntimeDependencyEditor -Item ScriptDependencies -Configuration $configuration -Defaults $script:runtimeDefaults)

        @($configuration.ScriptDependencies.Keys).Count | Should -Be 0
        Should -Invoke Read-YesNo -Times 1 -Exactly
    }

    It 'adds, updates and removes NuGet overrides and rejects invalid versions' {
        $configuration = Get-SetupRuntimeDependencyConfiguration -Config @{}
        $editPackage = { param($items) @($items | Where-Object { $_ -like 'A.Package =*' })[0] }
        foreach ($answer in @(
                'Add or update a package'
                $editPackage
                'Edit version'
                'Add or update a package'
                @{ Kind = 'RowAction'; Index = 1; Action = 'Remove' }
                'Back to advanced settings'
            )) { $script:runtimeMenuAnswers.Enqueue($answer) }
        foreach ($answer in @('A.Package', '1.0.0', '1.1.0', 'B.Package', 'not-a-version')) {
            $script:runtimeTextAnswers.Enqueue($answer)
        }

        [void](Invoke-SetupRuntimeDependencyEditor -Item NuGetDependencies -Configuration $configuration -Defaults $script:runtimeDefaults)

        @($configuration.NuGetDependencies.Keys).Count | Should -Be 0
        $script:runtimeMenuAnswers.Count | Should -Be 0
        $script:runtimeTextAnswers.Count | Should -Be 0
    }

    It 'resets every NuGet override and keeps shared packages enabled' {
        $configuration = Get-SetupRuntimeDependencyConfiguration -Config @{
            nugetDependencies = @{ 'A.Package' = '1.0.0' }
        }
        $script:runtimeMenuAnswers.Enqueue('Reset NuGet overrides to shared defaults')
        $script:runtimeMenuAnswers.Enqueue('Back to advanced settings')

        [void](Invoke-SetupRuntimeDependencyEditor -Item NuGetDependencies -Configuration $configuration -Defaults $script:runtimeDefaults)

        @($configuration.NuGetDependencies.Keys).Count | Should -Be 0
        $script:runtimeDefaults.NuGetDependencies['DotLiquid'] | Should -Be '2.3.260'
    }

    It 'preserves other dependency items when one item is edited' {
        $configuration = Get-SetupRuntimeDependencyConfiguration -Config @{
            pacCliVersion = '2.15.0'
            scriptDependencies = @{ 'A.Module' = '1.0.0' }
        }
        $script:runtimeMenuAnswers.Enqueue('Set version')
        $script:runtimeMenuAnswers.Enqueue('Back to advanced settings')
        $script:runtimeTextAnswers.Enqueue('22')

        [void](Invoke-SetupRuntimeDependencyEditor -Item NodeVersion -Configuration $configuration -Defaults $script:runtimeDefaults)

        $configuration.PacCliVersion | Should -Be '2.15.0'
        $configuration.ScriptDependencies['A.Module'] | Should -Be '1.0.0'
    }

    It 'writes explicit values and removes keys reset to shared defaults' {
        $path = Join-Path $TestDrive 'alm-config.psd1'
        @'
@{
    provider = 'GitHub'
    # keep this comment
    pacCliVersion = '2.15.0'
    nodeVersion = '22'
    scriptDependencies = @{
        'A.Module' = '1.0.0'
    }
    unrelated = 'keep'
}
'@ | Set-Content -LiteralPath $path -NoNewline
        $configuration = Get-SetupRuntimeDependencyConfiguration -Config (Import-PowerShellDataFile -LiteralPath $path)
        $configuration.PacCliVersion = $null
        $configuration.NodeVersion = '26'
        $configuration.ScriptDependencies['B.Module'] = '2.0.0'
        $configuration.NuGetDependencies['DotLiquid'] = '2.3.260'

        Set-AlmConfigRuntimeDependenciesInFile -ConfigPath $path -Configuration $configuration -Defaults $script:runtimeDefaults | Should -BeTrue

        $content = Get-Content -LiteralPath $path -Raw
        $content | Should -Not -Match 'pacCliVersion'
        $content | Should -Match '# keep this comment'
        $content | Should -Match "unrelated = 'keep'"
        # Root entries stay at four spaces, so a rewritten or inserted map keeps its
        # entries at eight spaces and its closing brace at four.
        $content | Should -Match "(?m)^    scriptDependencies = @\{\r?\n        'A\.Module' = '1\.0\.0'\r?\n        'B\.Module' = '2\.0\.0'\r?\n    \}"
        $content | Should -Match "(?m)^    nugetDependencies = @\{\r?\n        'DotLiquid' = '2\.3\.260'\r?\n    \}"
        $updated = Import-PowerShellDataFile -LiteralPath $path
        $updated.nodeVersion | Should -Be '26'
        $updated.scriptDependencies['A.Module'] | Should -Be '1.0.0'
        $updated.scriptDependencies['B.Module'] | Should -Be '2.0.0'
        $updated.nugetDependencies['DotLiquid'] | Should -Be '2.3.260'
    }

    It 'leaves an unchanged dependency map and its comments intact' {
        $path = Join-Path $TestDrive 'alm-config-preserve-map.psd1'
        @'
@{
    provider = 'GitHub'
    scriptDependencies = @{
        # pinned by the application team
        'A.Module' = '1.0.0'
    }
}
'@ | Set-Content -LiteralPath $path -NoNewline
        $configuration = Get-SetupRuntimeDependencyConfiguration -Config (Import-PowerShellDataFile -LiteralPath $path)
        $configuration.PacCliVersion = '2.17.1'

        Set-AlmConfigRuntimeDependenciesInFile -ConfigPath $path -Configuration $configuration -Defaults $script:runtimeDefaults | Should -BeTrue

        $content = Get-Content -LiteralPath $path -Raw
        $content | Should -Match '# pinned by the application team'
        $content | Should -Match "'A.Module' = '1.0.0'"
        $updated = Import-PowerShellDataFile -LiteralPath $path
        $updated.pacCliVersion | Should -Be '2.17.1'
        $updated.scriptDependencies['A.Module'] | Should -Be '1.0.0'
    }

    It 'keeps an existing empty dependency map when it is unchanged' {
        $path = Join-Path $TestDrive 'alm-config-empty-map.psd1'
        Set-Content -LiteralPath $path -Value "@{`n    provider = 'GitHub'`n    scriptDependencies = @{}`n}`n" -NoNewline
        $configuration = Get-SetupRuntimeDependencyConfiguration -Config (Import-PowerShellDataFile -LiteralPath $path)
        $configuration.NodeVersion = '26'

        Set-AlmConfigRuntimeDependenciesInFile -ConfigPath $path -Configuration $configuration -Defaults $script:runtimeDefaults | Should -BeTrue

        $updated = Import-PowerShellDataFile -LiteralPath $path
        $updated.ContainsKey('scriptDependencies') | Should -BeTrue
        @($updated.scriptDependencies.Keys).Count | Should -Be 0
        $updated.nodeVersion | Should -Be '26'
    }

    It 'writes and then removes an explicit latest-stable selector' {
        $path = Join-Path $TestDrive 'alm-config-latest-stable.psd1'
        Set-Content -LiteralPath $path -Value "@{`n    provider = 'GitHub'`n}`n" -NoNewline
        $configuration = Get-SetupRuntimeDependencyConfiguration -Config @{}

        $configuration.PacCliVersion = ''
        Set-AlmConfigRuntimeDependenciesInFile -ConfigPath $path -Configuration $configuration -Defaults $script:runtimeDefaults | Should -BeTrue
        (Import-PowerShellDataFile -LiteralPath $path).pacCliVersion | Should -Be ''

        $configuration.PacCliVersion = $null
        Set-AlmConfigRuntimeDependenciesInFile -ConfigPath $path -Configuration $configuration -Defaults $script:runtimeDefaults | Should -BeTrue
        (Import-PowerShellDataFile -LiteralPath $path).ContainsKey('pacCliVersion') | Should -BeFalse
    }

    It 'removes every dependency key when each value is reset' {
        $path = Join-Path $TestDrive 'alm-config-reset.psd1'
        @'
@{
    pacCliVersion = '2.15.0'
    nodeVersion = '22'
    scriptDependencies = @{ 'A.Module' = '1.0.0' }
    nugetDependencies = @{ 'A.Package' = '1.0.0' }
}
'@ | Set-Content -LiteralPath $path -NoNewline
        $configuration = Get-SetupRuntimeDependencyConfiguration -Config (Import-PowerShellDataFile -LiteralPath $path)
        $configuration.PacCliVersion = $null
        $configuration.NodeVersion = $null
        $configuration.ScriptDependencies = [ordered]@{}
        $configuration.NuGetDependencies = [ordered]@{}

        Set-AlmConfigRuntimeDependenciesInFile -ConfigPath $path -Configuration $configuration -Defaults $script:runtimeDefaults | Should -BeTrue

        $updated = Import-PowerShellDataFile -LiteralPath $path
        $updated.ContainsKey('pacCliVersion') | Should -BeFalse
        $updated.ContainsKey('nodeVersion') | Should -BeFalse
        $updated.ContainsKey('scriptDependencies') | Should -BeFalse
        $updated.ContainsKey('nugetDependencies') | Should -BeFalse
    }

    It 'restores shared defaults after a reset and follows changed defaults' {
        $path = Join-Path $TestDrive 'alm-config-shared-default.psd1'
        Set-Content -LiteralPath $path -Value "@{`n    pacCliVersion = '2.15.0'`n}`n" -NoNewline
        $configuration = Get-SetupRuntimeDependencyConfiguration -Config (Import-PowerShellDataFile -LiteralPath $path)
        $configuration.PacCliVersion = $null
        Set-AlmConfigRuntimeDependenciesInFile -ConfigPath $path -Configuration $configuration -Defaults $script:runtimeDefaults | Should -BeTrue

        $reloaded = Get-SetupRuntimeDependencyConfiguration -Config (Import-PowerShellDataFile -LiteralPath $path)
        $reloaded.PacCliVersion | Should -BeNullOrEmpty
        Get-SetupRuntimeDependencyStepSummary -Item PacCliVersion -Configuration $reloaded -Defaults $script:runtimeDefaults |
            Should -Be 'Shared default (2.17.1)'

        $changedDefaultsPath = Join-Path $TestDrive 'changed-defaults.psd1'
        Set-Content -LiteralPath $changedDefaultsPath -Value "@{`n    pacCliVersion = '2.17.0'`n}" -NoNewline
        $changedDefaults = Get-SetupRuntimeDependencyDefaults -Path $changedDefaultsPath
        Get-SetupRuntimeDependencyStepSummary -Item PacCliVersion -Configuration $reloaded -Defaults $changedDefaults |
            Should -Be 'Shared default (2.17.0)'
    }

    It 'declines to write invalid dependencies or under WhatIf' {
        $path = Join-Path $TestDrive 'alm-config-invalid.psd1'
        Set-Content -LiteralPath $path -Value "@{`n    provider = 'GitHub'`n}`n" -NoNewline
        $before = (Get-FileHash -LiteralPath $path).Hash
        $configuration = Get-SetupRuntimeDependencyConfiguration -Config @{ pacCliVersion = 'latest' }

        { Set-AlmConfigRuntimeDependenciesInFile -ConfigPath $path -Configuration $configuration -Defaults $script:runtimeDefaults } |
            Should -Throw '*invalid value*'
        (Get-FileHash -LiteralPath $path).Hash | Should -Be $before

        $configuration.PacCliVersion = '2.17.1'
        Set-AlmConfigRuntimeDependenciesInFile -ConfigPath $path -Configuration $configuration -Defaults $script:runtimeDefaults -WhatIf |
            Should -BeFalse
        (Get-FileHash -LiteralPath $path).Hash | Should -Be $before
    }

    It 'inserts dependency keys into an existing configuration' {
        $path = Join-Path $TestDrive 'alm-config-insert.psd1'
        Set-Content -LiteralPath $path -Value "@{`n    provider = 'GitHub'`n}`n" -NoNewline
        $configuration = Get-SetupRuntimeDependencyConfiguration -Config @{
            pacCliVersion = '2.15.0'
            nodeVersion = '22'
            scriptDependencies = @{ 'A.Module' = '1.0.0' }
            nugetDependencies = @{ 'A.Package' = '1.0.0' }
        }

        Set-AlmConfigRuntimeDependenciesInFile -ConfigPath $path -Configuration $configuration -Defaults $script:runtimeDefaults | Should -BeTrue

        $updated = Import-PowerShellDataFile -LiteralPath $path
        $updated.pacCliVersion | Should -Be '2.15.0'
        $updated.nodeVersion | Should -Be '22'
        $updated.scriptDependencies['A.Module'] | Should -Be '1.0.0'
        $updated.nugetDependencies['A.Package'] | Should -Be '1.0.0'
        $updated.provider | Should -Be 'GitHub'
    }

    It 'removes the static analysis block when all overrides are reset' {
        $path = Join-Path $TestDrive 'static-analysis-reset.psd1'
        Set-Content -LiteralPath $path -Value @'
@{
    provider = 'GitHub'
    staticAnalysis = @{
        exclude = @('legacy/*')
    }
}
'@

        (Set-AlmConfigSetupSettingsInFile -ConfigPath $path -Settings @{ staticAnalysis = [ordered]@{} }) | Should -BeTrue

        $updated = Get-AlmConfigForSetup -ConfigPath $path
        $updated.Contains('staticAnalysis') | Should -BeFalse
        $updated.provider | Should -Be 'GitHub'
    }

    It 'rejects writing and removing the same dependency key' {
        $path = Join-Path $TestDrive 'alm-config-conflict.psd1'
        Set-Content -LiteralPath $path -Value "@{`n    provider = 'GitHub'`n}`n" -NoNewline

        { Set-AlmConfigSetupSettingsInFile -ConfigPath $path -Settings @{ pacCliVersion = '2.17.1' } -RemoveSetting @('pacCliVersion') } |
            Should -Throw '*cannot be written and removed*'
    }

    It 'renders the dependency table for the browser host' {
        Mock Get-SetupWebHost { [pscustomobject]@{ Active = $true } }
        Mock Add-SetupWebContentBlock { $script:runtimeWebBlocks += ,$Block }
        $script:runtimeWebBlocks = @()
        $configuration = Get-SetupRuntimeDependencyConfiguration -Config @{ nodeVersion = '22' }

        Show-SetupRuntimeDependencyTable -Configuration $configuration -Defaults $script:runtimeDefaults

        $script:runtimeWebBlocks.Count | Should -Be 1
        $script:runtimeWebBlocks[0].columns | Should -Be @('Setting', 'Repository override', 'Shared default', 'Used by')
        $nodeRow = @($script:runtimeWebBlocks[0].rows | Where-Object { $_[0] -eq 'Node.js version' })[0]
        $nodeRow[1] | Should -Be '22'
        $nodeRow[2] | Should -Be '26'
        $nodeRow[3] | Should -Match 'BUILD, IMPORT'
    }

    It 'renders the dependency table in the console' {
        Mock Get-SetupWebHost { $null }
        $configuration = Get-SetupRuntimeDependencyConfiguration -Config @{}

        { Show-SetupRuntimeDependencyTable -Configuration $configuration -Defaults $script:runtimeDefaults } | Should -Not -Throw
    }

    It 'creates a complete Advanced step that reports edits' {
        $wizardState = [pscustomobject]@{
            RuntimeDependencies = Get-SetupRuntimeDependencyConfiguration -Config @{}
            RuntimeDependencyDefaults = $script:runtimeDefaults
            RuntimeDependenciesChanged = $false
        }
        Set-Variable -Name SetupCommandBindingOverrides -Scope Global -Value @{
            'Invoke-SetupRuntimeDependencyEditor' = {
                [CmdletBinding()]
                param($Item, $Configuration, $Defaults, $HelpDocRelativePath, $HelpRef)
                $null = @($Item, $Defaults, $HelpDocRelativePath, $HelpRef)
                $Configuration.NodeVersion = '22'
                $Configuration
            }
        }
        try {
            $step = New-SetupRuntimeDependencyWizardStep -Item NodeVersion -Name 'Node.js version' -WizardState $wizardState -HelpRef 'test'

            $step.IsComplete | Should -BeTrue
            (& $step.Summary) | Should -Be 'Shared default (26)'

            & $step.Action
        }
        finally {
            Remove-Variable -Name SetupCommandBindingOverrides -Scope Global -ErrorAction SilentlyContinue
        }

        $wizardState.RuntimeDependencies.NodeVersion | Should -Be '22'
        $wizardState.RuntimeDependenciesChanged | Should -BeTrue
        (& $step.Summary) | Should -Be '22'
    }
}
Describe 'Setup build, export and deployment tuning' {
    BeforeAll {
        $script:tuningDefaultsPath = Join-Path (Split-Path $PSScriptRoot -Parent) 'alm-config-defaults.psd1'
    }

    BeforeEach {
        $script:tuningMenuAnswers = [System.Collections.Generic.Queue[object]]::new()
        $script:tuningTextAnswers = [System.Collections.Generic.Queue[string]]::new()
    }

    It 'mirrors the shared defaults file' {
        $defaults = Get-SetupBuildExportTuningDefaultSettings
        $shared = Import-PowerShellDataFile $script:tuningDefaultsPath

        $defaults['buildVersion.default'] | Should -Be $shared.buildVersion.default
        $defaults['buildVersion.branches'].Count | Should -Be @($shared.buildVersion.branches.Keys).Count
        $defaults['export.parallel'] | Should -Be $shared.export.parallel
        $defaults['export.maxParallel'] | Should -Be $shared.export.maxParallel
        $defaults['export.maxConcurrentOperations'] | Should -Be $shared.export.maxConcurrentOperations
        $defaults['build.parallel'] | Should -Be $shared.build.parallel
        $defaults['build.maxParallel'] | Should -Be $shared.build.maxParallel
        $defaults['build.versionCollisionGuard'] | Should -Be $shared.build.versionCollisionGuard
        $defaults['usePackageDeployer'] | Should -Be $shared.usePackageDeployer
        $defaults['workarounds.agentFileAttachmentPaths'] | Should -Be $shared.workarounds.agentFileAttachmentPaths
        $defaults['importTimeoutSeconds'] | Should -Be $shared.importTimeoutSeconds
    }

    It 'hides workaround tuning controls when the target version does not support them' {
        $previousProfile = Get-Variable -Name SetupVersionProfile -Scope Script -ErrorAction SilentlyContinue
        try {
            $script:SetupVersionProfile = Resolve-AlmVersionProfile -Ref 'v1.37.1'
            $settings = [ordered]@{}
            (Test-SetupVersionCapabilitySupported -Capability 'workarounds') | Should -BeFalse
            (Test-SetupVersionCapabilitySupported -Capability 'package-deployer') | Should -BeFalse
            (Test-SetupBuildExportTuningDefinitionSupported -Definition ([pscustomobject]@{ Path = 'workarounds.agentFileAttachmentPaths' })) | Should -BeFalse
            (Test-SetupBuildExportTuningDefinitionSupported -Definition ([pscustomobject]@{ Path = 'usePackageDeployer' })) | Should -BeFalse
            (Test-SetupBuildExportTuningDefinitionSupported -Definition ([pscustomobject]@{ Path = 'build.parallel' })) | Should -BeTrue
            Get-SetupBuildExportTuningSummary -Settings $settings | Should -Not -Match 'agent attachment paths'
            Get-SetupBuildExportTuningSummary -Settings $settings | Should -Not -Match 'Package Deployer'
            Get-SetupBuildExportTuningScopeSummary -Settings $settings -Scope Build | Should -Not -Match 'agent attachment paths'
            Get-SetupBuildExportTuningScopeSummary -Settings $settings -Scope Build | Should -Not -Match 'Package Deployer'
            Mock Select-FromMenu { $null }
            $result = Invoke-SetupBuildExportTuningEditor `
                -Settings $settings `
                -Scope Build `
                -HelpDocRelativePath 'docs/setup/build-export-tuning.md' `
                -HelpRef 'test'
            $result.Keys | Should -Not -Contain 'workarounds.agentFileAttachmentPaths'
            Should -Invoke Select-FromMenu -Times 1 -Exactly
        }
        finally {
            if ($null -ne $previousProfile) {
                Set-Variable -Name SetupVersionProfile -Scope Script -Value $previousProfile.Value
            }
            else {
                Remove-Variable -Name SetupVersionProfile -Scope Script -ErrorAction SilentlyContinue
            }
        }
    }

    It 'reads explicit overrides and treats omitted, null and blank values as inherited' {
        $settings = Get-SetupBuildExportTuningSettings -Config @{
            buildVersion         = @{ default = '2.1'; branches = @{ main = '3.0' } }
            export               = @{ parallel = $false; maxParallel = ''; maxConcurrentOperations = 6 }
            build                = @{ parallel = $null; maxParallel = 3; versionCollisionGuard = $false }
            workarounds          = @{ agentFileAttachmentPaths = $false }
            importTimeoutSeconds = 3600
        }

        $settings.Keys | Should -Be @(
            'buildVersion.default'
            'buildVersion.branches'
            'export.parallel'
            'export.maxConcurrentOperations'
            'build.maxParallel'
            'build.versionCollisionGuard'
            'workarounds.agentFileAttachmentPaths'
            'importTimeoutSeconds'
        )
        $settings['export.parallel'] | Should -BeFalse
        $settings['build.versionCollisionGuard'] | Should -BeFalse
        $settings['workarounds.agentFileAttachmentPaths'] | Should -BeFalse
        $settings['buildVersion.branches']['main'] | Should -Be '3.0'
    }

    It 'validates version formats, branch names and integer ranges' {
        { Test-SetupBuildExportTuningSettings -Settings @{ 'buildVersion.default' = '01.0' } } | Should -Throw '*buildVersion.default*'
        { Test-SetupBuildExportTuningSettings -Settings @{ 'buildVersion.default' = '1' } } | Should -Throw '*buildVersion.default*'
        { Test-SetupBuildExportTuningSettings -Settings @{ 'buildVersion.default' = '2147483648.0' } } | Should -Throw '*32-bit*'
        { Test-SetupBuildExportTuningSettings -Settings @{ 'export.maxParallel' = 9 } } | Should -Throw '*export.maxParallel*'
        { Test-SetupBuildExportTuningSettings -Settings @{ 'export.maxParallel' = '4' } } | Should -Throw '*export.maxParallel*'
        { Test-SetupBuildExportTuningSettings -Settings @{ 'export.parallel' = 'yes' } } | Should -Throw '*export.parallel*'
        { Test-SetupBuildExportTuningSettings -Settings @{ 'usePackageDeployer' = 'true' } } | Should -Throw '*usePackageDeployer*'
        { Test-SetupBuildExportTuningSettings -Settings @{ 'importTimeoutSeconds' = 0 } } | Should -Throw '*importTimeoutSeconds*'
        { Test-SetupBuildExportTuningSettings -Settings @{ 'unknown.setting' = 1 } } | Should -Throw '*not a supported*'
        Test-SetupBuildExportTuningSettings -Settings @{
            'buildVersion.default'           = '0.0'
            'export.maxConcurrentOperations' = 8
            'importTimeoutSeconds'           = 2147483647
        } | Should -BeTrue
    }

    It 'describes the shared operation timeout beyond solution imports' {
        $definition = @(Get-SetupBuildExportTuningDefinition | Where-Object Path -eq 'importTimeoutSeconds')[0]
        $definition.Description | Should -Match 'parallel export'
        $definition.Description | Should -Match 'worker waits'
    }

    It 'validates branch override keys and versions' {
        { Test-SetupBuildExportTuningSettings -Settings @{ 'buildVersion.branches' = 'main' } } | Should -Throw '*hashtable*'
        { Test-SetupBuildExportTuningSettings -Settings @{ 'buildVersion.branches' = @{ '' = '1.0' } } } | Should -Throw '*non-empty*'
        { Test-SetupBuildExportTuningSettings -Settings @{ 'buildVersion.branches' = @{ 'refs/heads/main' = '1.0' } } } | Should -Throw '*not a ref*'
        { Test-SetupBuildExportTuningSettings -Settings @{ 'buildVersion.branches' = @{ 'feature//x' = '1.0' } } } | Should -Throw '*empty path segment*'
        { Test-SetupBuildExportTuningSettings -Settings @{ 'buildVersion.branches' = @{ 'feature x' = '1.0' } } } | Should -Throw '*whitespace*'
        { Test-SetupBuildExportTuningSettings -Settings @{ 'buildVersion.branches' = @{ main = '1' } } } | Should -Throw "*branch 'main'*"
        Test-SetupBuildExportTuningSettings -Settings @{ 'buildVersion.branches' = @{ main = '1.0'; 'release/1.x' = '1.4' } } | Should -BeTrue
    }

    It 'merges defaults with overrides and summarizes effective values' {
        $settings = [ordered]@{
            'buildVersion.default'  = '2.0'
            'buildVersion.branches' = [ordered]@{ main = '3.0' }
            'export.parallel'       = $false
            'build.maxParallel'     = 6
        }

        $effective = Get-SetupBuildExportTuningEffectiveSettings -Settings $settings
        $effective['buildVersion.default'] | Should -Be '2.0'
        $effective['export.maxParallel'] | Should -Be 2

        Get-SetupBuildExportTuningSummary -Settings $settings |
            Should -Be 'Version 2.0 (1 branch override(s)); export sequential (max 2/4); build parallel (max 6, collision guard on, Package Deployer off, agent attachment paths on); import timeout 10800s'
        Get-SetupBuildExportTuningScopeSummary -Settings $settings -Scope Version | Should -Be '2.0; main=3.0'
        Get-SetupBuildExportTuningScopeSummary -Settings $settings -Scope Export | Should -Be 'Sequential; max parallel 2; 4 concurrent operations'
        Get-SetupBuildExportTuningScopeSummary -Settings $settings -Scope Build | Should -Be 'Parallel; max parallel 6; collision guard on; Package Deployer off; agent attachment paths on'
        $settings['usePackageDeployer'] = $true
        Get-SetupBuildExportTuningScopeSummary -Settings $settings -Scope Build | Should -Match 'Package Deployer on'
        Get-SetupBuildExportTuningScopeSummary -Settings $settings -Scope Import | Should -Be 'Import timeout 10800s'
        Get-SetupBuildExportTuningWarning -Settings $settings | Should -BeNullOrEmpty
    }

    It 'reports invalid values without breaking the setup map' {
        $settings = [ordered]@{ 'buildVersion.default' = '01.0' }

        Get-SetupBuildExportTuningSummary -Settings $settings | Should -Match '^Invalid build, export or deployment tuning:'
        Get-SetupBuildExportTuningScopeSummary -Settings $settings -Scope Version | Should -Match '^Invalid:'
        Get-SetupBuildExportTuningScopeSummary -Settings $settings -Scope Export | Should -Not -Match '^Invalid:'
        Get-SetupBuildExportTuningWarning -Settings $settings | Should -Match 'Fix 1 build, export or deployment setting'
        { Show-SetupBuildExportTuningTable -Settings $settings } | Should -Not -Throw
    }

    It 'emits Package Deployer runner and feature warnings from shared diagnostics' {
        $settings = [ordered]@{ usePackageDeployer = $true }
        $runnerConfiguration = [ordered]@{
            GitHub = @{ default = @{ runsOn = @('ubuntu-latest') } }
        }
        $runtimeDependencies = [pscustomobject]@{ PacCliVersion = 'prerelease' }
        $solutions = @([pscustomobject]@{ name = 'Core'; deployUnmanaged = $true })

        $warning = Get-SetupPackageDeployerWarning `
            -BuildExportTuning $settings `
            -RunnerConfiguration $runnerConfiguration `
            -RuntimeDependencies $runtimeDependencies `
            -Solutions $solutions `
            -Provider 'GitHub'
        $warning | Should -Match '\[ALM-118\]'
        $warning | Should -Match '\(\+3 more\)'

        $runnerWarning = Get-SetupPackageDeployerWarning `
            -BuildExportTuning $settings `
            -RunnerConfiguration $runnerConfiguration `
            -RuntimeDependencies $runtimeDependencies `
            -Solutions $solutions `
            -Provider 'GitHub' `
            -Code 'ALM-118'
        $runnerWarning | Should -Match '\[ALM-118\]'
        $runnerWarning | Should -Not -Match 'ALM-119'

        $limitationWarning = Get-SetupPackageDeployerWarning `
            -BuildExportTuning $settings `
            -RunnerConfiguration @{ GitHub = @{ default = @{ runsOn = @('windows-latest') } } } `
            -RuntimeDependencies $runtimeDependencies `
            -Solutions $solutions `
            -Provider 'GitHub' `
            -Code 'ALM-119'
        $limitationWarning | Should -Match '\[ALM-119\]'
        $limitationWarning | Should -Match 'deployUnmanaged'
        $limitationWarning | Should -Match '\(\+1 more\)'

        Get-SetupPackageDeployerWarning -BuildExportTuning ([ordered]@{ usePackageDeployer = $false }) -RunnerConfiguration $runnerConfiguration | Should -BeNullOrEmpty
        Get-SetupPackageDeployerWarning -BuildExportTuning $settings -RunnerConfiguration @{ GitHub = @{ default = @{ runsOn = @('windows-latest') } } } -RuntimeDependencies ([pscustomobject]@{ PacCliVersion = '2.17.1' }) -Solutions @(@{ name = 'Core' }) -Provider 'GitHub' | Should -BeNullOrEmpty

        Get-SetupPackageDeployerConfigurationIssue -BuildExportTuning $settings -DataverseRequirement ([pscustomobject]@{ RequiresDataverse = $true }) | Should -Be ''
        Get-SetupPackageDeployerConfigurationIssue -BuildExportTuning $settings -DataverseRequirement ([pscustomobject]@{ RequiresDataverse = $false }) |
            Should -Match 'requires Dataverse'
        Get-SetupPackageDeployerConfigurationIssue -BuildExportTuning ([ordered]@{ usePackageDeployer = $false }) -DataverseRequirement ([pscustomobject]@{ RequiresDataverse = $false }) | Should -Be ''

        $suppressed = Get-SetupPackageDeployerWarning `
            -BuildExportTuning $settings `
            -RunnerConfiguration $runnerConfiguration `
            -RuntimeDependencies $runtimeDependencies `
            -Solutions $solutions `
            -Provider 'GitHub' `
            -Suppressions @(@{ id = 'ALM-118'; scope = 'global'; reason = 'Accepted runner.' })
        $suppressed | Should -Not -Match 'ALM-118'
        $suppressed | Should -Match 'ALM-119'

        $wizardState = [pscustomobject]@{
            BuildExportTuning     = $settings
            RunnerConfiguration   = $runnerConfiguration
            RuntimeDependencies   = $runtimeDependencies
            SolutionData          = [pscustomobject]@{ Solutions = $solutions }
            DataverseRequirement  = [pscustomobject]@{ RequiresDataverse = $true }
            ConfigurationSettings = [ordered]@{ warningSuppressions = @(@{ id = 'ALM-118'; scope = 'global'; reason = 'Accepted runner.' }) }
        }
        $wizardWarning = Get-SetupWizardPackageDeployerWarning -WizardState $wizardState -Provider 'GitHub'
        $wizardWarning | Should -Not -Match 'ALM-118'
        $wizardWarning | Should -Match 'ALM-119'

        $step = New-SetupBuildExportTuningWizardStep -Scope Build -Name 'Build tuning' -WizardState ([pscustomobject]@{
                BuildExportTuning     = $settings
                RunnerConfiguration   = [ordered]@{ GitHub = @{ default = @{ runsOn = @('windows-latest') } } }
                RuntimeDependencies   = [pscustomobject]@{ PacCliVersion = 'prerelease' }
                SolutionData          = [pscustomobject]@{ Solutions = @(@{ name = 'Core' }) }
                DataverseRequirement  = [pscustomobject]@{ RequiresDataverse = $true }
                ConfigurationSettings = [ordered]@{}
            }) -HelpRef 'test' -Provider 'GitHub'
        (& $step.Warning) | Should -Match 'ALM-119'
        (& $step.Warning) | Should -Not -Match 'ALM-118'
    }

    It 'writes only changed settings and preserves unknown keys, comments and unrelated configuration' {
        $configPath = Join-Path $TestDrive ([guid]::NewGuid().ToString('N') + '.psd1')
        Set-Content -LiteralPath $configPath -Value @'
@{
    # keep root comment
    buildVersion = @{
        default = '1.0'
        branches = @{
            main = '2.0'
        }
    }
    export = @{
        parallel = $true
        custom = 'keep' # keep sibling comment
    }
    dataJobs = @{
        maxParallel = 4
        auditTrail = 'keep'
    }
    solutions = @(@{ name = 'Core' })
}
'@
        $settings = [ordered]@{
            'buildVersion.default'           = '1.5'
            'buildVersion.branches'          = [ordered]@{ main = '2.1'; 'release/1.x' = '1.4' }
            'export.parallel'                = $true
            'build.parallel'                 = $false
            'build.maxParallel'              = 4
            'build.versionCollisionGuard'    = $false
            'usePackageDeployer'             = $true
            'workarounds.agentFileAttachmentPaths' = $false
            'importTimeoutSeconds'           = 9000
        }

        Set-AlmConfigBuildExportTuningInFile -ConfigPath $configPath -Settings $settings | Should -BeTrue
        Set-AlmConfigBuildExportTuningInFile -ConfigPath $configPath -Settings $settings | Should -BeFalse

        $saved = Import-PowerShellDataFile $configPath
        $saved.buildVersion.default | Should -Be '1.5'
        $saved.buildVersion.branches['main'] | Should -Be '2.1'
        $saved.buildVersion.branches['release/1.x'] | Should -Be '1.4'
        $saved.export.parallel | Should -BeTrue
        $saved.export.custom | Should -Be 'keep'
        $saved.build.parallel | Should -BeFalse
        $saved.build.maxParallel | Should -Be 4
        $saved.build.versionCollisionGuard | Should -BeFalse
        $saved.usePackageDeployer | Should -BeTrue
        $saved.workarounds.agentFileAttachmentPaths | Should -BeFalse
        $saved.importTimeoutSeconds | Should -Be 9000
        $saved.dataJobs.maxParallel | Should -Be 4
        $saved.dataJobs.auditTrail | Should -Be 'keep'
        $saved.solutions[0].name | Should -Be 'Core'
        $raw = Get-Content -LiteralPath $configPath -Raw
        $raw | Should -Match '# keep root comment'
        $raw | Should -Match '# keep sibling comment'
    }

    It 'removes reset overrides and keeps unknown sibling keys' {
        $configPath = Join-Path $TestDrive ([guid]::NewGuid().ToString('N') + '.psd1')
        Set-Content -LiteralPath $configPath -Value @'
@{
    buildVersion = @{
        default = '1.0'
        branches = @{ main = '2.0' }
    }
    export = @{
        parallel = $false
        custom = 'keep'
    }
    importTimeoutSeconds = 3600
    usePackageDeployer = $true
    dataJobs = @{
        maxParallel = 4
    }
}
'@

        Set-AlmConfigBuildExportTuningInFile -ConfigPath $configPath -Settings ([ordered]@{}) | Should -BeTrue

        $saved = Import-PowerShellDataFile $configPath
        $saved.ContainsKey('buildVersion') | Should -BeFalse
        $saved.ContainsKey('importTimeoutSeconds') | Should -BeFalse
        $saved.ContainsKey('usePackageDeployer') | Should -BeFalse
        $saved.export.custom | Should -Be 'keep'
        $saved.export.ContainsKey('parallel') | Should -BeFalse
        $saved.dataJobs.maxParallel | Should -Be 4
    }

    It 'creates a missing configuration and inserts missing blocks' {
        $configPath = Join-Path $TestDrive ([guid]::NewGuid().ToString('N') + '.psd1')

        { Set-AlmConfigBuildExportTuningInFile `
                -ConfigPath $configPath `
                -Settings ([ordered]@{ 'build.total' = 1 }) `
                -CreateIfMissing } | Should -Throw '*Unsupported build, export or deployment tuning setting*'
        Test-Path -LiteralPath $configPath | Should -BeFalse

        Set-AlmConfigBuildExportTuningInFile `
            -ConfigPath $configPath `
            -Settings ([ordered]@{ 'export.maxParallel' = 5 }) `
            -CreateIfMissing | Should -BeTrue

        $saved = Import-PowerShellDataFile $configPath
        $saved.export.maxParallel | Should -Be 5
    }

    It 'supports WhatIf without changing the file' {
        $configPath = Join-Path $TestDrive ([guid]::NewGuid().ToString('N') + '.psd1')
        Set-Content -LiteralPath $configPath -Value '@{}'
        $before = Get-Content -LiteralPath $configPath -Raw

        Set-AlmConfigBuildExportTuningInFile -ConfigPath $configPath -Settings ([ordered]@{ 'build.parallel' = $false }) -WhatIf | Should -BeFalse
        Get-Content -LiteralPath $configPath -Raw | Should -Be $before
    }

    It 'keeps the previous value when a typed integer is invalid' {
        Mock Select-FromMenu { $script:tuningMenuAnswers.Dequeue() }
        Mock Read-TextWithDefault { $script:tuningTextAnswers.Dequeue() }
        foreach ($answer in @(1, 4)) { $script:tuningMenuAnswers.Enqueue($answer) }
        $script:tuningTextAnswers.Enqueue('not-a-number')
        $settings = [ordered]@{ 'export.maxParallel' = 3 }

        $result = Invoke-SetupBuildExportTuningEditor `
            -Settings $settings `
            -Scope Export `
            -HelpDocRelativePath 'docs/setup/build-export-tuning.md' `
            -HelpRef 'test'

        $result['export.maxParallel'] | Should -Be 3
        Should -Invoke Read-TextWithDefault -Times 1 -Exactly
    }

    It 'edits an integer and resets it with empty input' {
        Mock Select-FromMenu { $script:tuningMenuAnswers.Dequeue() }
        Mock Read-TextWithDefault { $script:tuningTextAnswers.Dequeue() }
        foreach ($answer in @(1, 1, 4)) { $script:tuningMenuAnswers.Enqueue($answer) }
        $script:tuningTextAnswers.Enqueue('5')
        $script:tuningTextAnswers.Enqueue('')
        $settings = [ordered]@{}

        $result = Invoke-SetupBuildExportTuningEditor `
            -Settings $settings `
            -Scope Export `
            -HelpDocRelativePath 'docs/setup/build-export-tuning.md' `
            -HelpRef 'test'

        $result.Contains('export.maxParallel') | Should -BeFalse
        $settings.Count | Should -Be 0
    }

    It 'stores an unset Boolean as true instead of treating it as a reset' {
        Mock Select-FromMenu { $script:tuningMenuAnswers.Dequeue() }
        # Select export.parallel, choose $true, then Done.
        foreach ($answer in @(0, 0, 4)) { $script:tuningMenuAnswers.Enqueue($answer) }
        $settings = [ordered]@{}

        $result = Invoke-SetupBuildExportTuningEditor `
            -Settings $settings `
            -Scope Export `
            -HelpDocRelativePath 'docs/setup/build-export-tuning.md' `
            -HelpRef 'test'

        $result['export.parallel'] | Should -BeTrue
    }

    It 'offers a shipped-default reset only for an overridden Boolean' {
        Mock Select-FromMenu { $script:tuningMenuAnswers.Dequeue() }
        # Overridden: Use shipped default, then not overridden: false, then Done.
        foreach ($answer in @(0, 0, 0, 1, 4)) { $script:tuningMenuAnswers.Enqueue($answer) }
        $settings = [ordered]@{ 'export.parallel' = $true }

        $result = Invoke-SetupBuildExportTuningEditor `
            -Settings $settings `
            -Scope Export `
            -HelpDocRelativePath 'docs/setup/build-export-tuning.md' `
            -HelpRef 'test'

        $result['export.parallel'] | Should -BeFalse
        Should -Invoke Select-FromMenu -Times 5 -Exactly
    }

    It 'adds, updates and removes branch overrides' {
        Mock Select-FromMenu { $script:tuningMenuAnswers.Dequeue() }
        Mock Read-TextWithDefault { $script:tuningTextAnswers.Dequeue() }
        Mock Read-YesNo { $true }
        # Version: branches > add > branch name > version > back > done.
        foreach ($answer in @(1, 0, 3, 4)) { $script:tuningMenuAnswers.Enqueue($answer) }
        $script:tuningTextAnswers.Enqueue('release/2.x')
        $script:tuningTextAnswers.Enqueue('2.0')
        $settings = [ordered]@{}

        $result = Invoke-SetupBuildExportTuningEditor `
            -Settings $settings `
            -Scope Version `
            -HelpDocRelativePath 'docs/setup/build-export-tuning.md' `
            -HelpRef 'test'
        $result['buildVersion.branches']['release/2.x'] | Should -Be '2.0'

        # Version: branches > select the entry > remove it > back > done.
        foreach ($answer in @(1, 1, 1, 1, 4)) { $script:tuningMenuAnswers.Enqueue($answer) }
        $result = Invoke-SetupBuildExportTuningEditor `
            -Settings $result `
            -Scope Version `
            -HelpDocRelativePath 'docs/setup/build-export-tuning.md' `
            -HelpRef 'test'
        $result.Contains('buildVersion.branches') | Should -BeFalse
    }

    It 'resets a whole scope' {
        Mock Select-FromMenu { $script:tuningMenuAnswers.Dequeue() }
        foreach ($answer in @(5, 6)) { $script:tuningMenuAnswers.Enqueue($answer) }
        $settings = [ordered]@{
            'build.parallel'              = $false
            'build.maxParallel'           = 6
            'build.versionCollisionGuard' = $false
            'workarounds.agentFileAttachmentPaths' = $false
            'export.parallel'             = $false
        }

        $result = Invoke-SetupBuildExportTuningEditor `
            -Settings $settings `
            -Scope Build `
            -HelpDocRelativePath 'docs/setup/build-export-tuning.md' `
            -HelpRef 'test'

        $result.Keys | Should -Be @('export.parallel')
    }

    It 'returns the current draft when the editor menu is cancelled' {
        Mock Select-FromMenu { $null }
        $settings = [ordered]@{ 'importTimeoutSeconds' = 7200 }

        $result = Invoke-SetupBuildExportTuningEditor `
            -Settings $settings `
            -Scope Import `
            -HelpDocRelativePath 'docs/setup/build-export-tuning.md' `
            -HelpRef 'test'

        $result['importTimeoutSeconds'] | Should -Be 7200
    }

    It 'marks the Advanced wizard step changed when the editor returns a different value' {
        $state = [pscustomobject]@{
            BuildExportTuning        = [ordered]@{}
            BuildExportTuningChanged = $false
        }
        Set-Variable -Name SetupCommandBindingOverrides -Scope Global -Value @{
            'Invoke-SetupBuildExportTuningEditor' = {
                param($Settings, $Scope, $HelpDocRelativePath, $HelpRef)
                $null = @($Settings, $Scope, $HelpDocRelativePath, $HelpRef)
                return [ordered]@{ 'export.maxParallel' = 6 }
            }
            'Get-SetupBuildExportTuningScopeSummary' = {
                param($Settings, $Scope)
                $null = @($Settings, $Scope)
                'stubbed summary'
            }
        }
        try {
            $step = New-SetupBuildExportTuningWizardStep -Scope Export -Name 'Export concurrency' -WizardState $state -HelpRef 'test'
            & $step.Summary | Should -Be 'stubbed summary'
            & $step.Action
        }
        finally {
            Remove-Variable -Name SetupCommandBindingOverrides -Scope Global -ErrorAction SilentlyContinue
        }

        $state.BuildExportTuning['export.maxParallel'] | Should -Be 6
        $state.BuildExportTuningChanged | Should -BeTrue
    }
}

Describe 'Configuration ownership reporting' {
    It 'classifies managed, preserved and unsupported settings without executing values' {
        $config = @{
            provider            = 'GitHub'
            repository          = 'owner/repo'
            ref                 = 'main'
            GitHubUseEnvironments = $true
            cloud            = 'test'
            requiresDataverse = $false
            dataverseDependentModules = @('solutions')
            cmrApps             = @(@{
                    key                          = 'contacts'
                    connectionReferenceOverrides = @{}
                    appSettings                  = @{}
                    configurationFiles           = @()
                    customAppSetting             = 'keep'
                })
            cmrCliVersion       = '1.2.0'
            cmrNodeVersion      = '24.24.0'
            buildValidation     = @{ baselineRelease = '@TEST'; handEdited = 'keep' }
            branches            = @{
                main = @{
                    developmentEnvironment = 'Dev-main'
                    deploymentEnvironments = @('TEST')
                    customBranchSetting    = 'keep'
                    buildValidation        = @{ environmentName = 'Build-main'; baselineRelease = '@TEST'; legacyFlag = $true }
                }
            }
            solutions           = @(
                @{
                    name          = 'Core'
                    deployUnmanaged = $false
                    legacySetting = 'keep'
                    codeSites     = @(
                        @{ path = 'sites/portal'; dependsOn = @('phase:customizationsPublished'); mystery = 'keep' }
                        'sites/second'
                    )
                    mappings      = @(
                        @{ type = 'Folder'; source = 'web'; destination = 'WebResources'; customMapping = 'keep' }
                    )
                    managedIdentities = @(
                        @{
                            name          = 'contoso-keyvault'
                            applicationId = '$(KEYVAULT_APP_ID)'
                            customIdentity = 'keep'
                            component     = @{ type = 'PluginPackage'; name = 'contoso_Contoso.Plugins'; customComponent = 'keep' }
                        }
                    )
                }
            )
            d365Apps            = @(@{ uniqueName = 'msdyn_SalesApp'; minimumVersion = '1.0.0.0'; futureProperty = 'keep' })
            data                = @(
                @{ tableName = 'contact'; filterValues = @(@{ 'name:Like' = 'A%' }); unknownDataKey = 'keep' }
            )
            sharepointpnp = @{
                siteUrlEnvironmentVariable = 'SHAREPOINT_SITE_URL'
                customPnpOption = 'keep'
                sets = @(@{
                    name = 'Core'
                    path = 'sharepoint/core'
                    customSetOption = 'keep'
                })
            }
            hooks               = @{ preDeploy = @(); notAStage = @() }
            workarounds         = @{ agentFileAttachmentPaths = $true; customWorkaround = 'keep' }
            mysteryKey          = 42
        }

        $ownership = @(Get-SetupConfigurationOwnership -Configuration $config)

        ($ownership | Where-Object Path -eq 'provider').Status | Should -Be 'Managed'
        ($ownership | Where-Object Path -eq 'GitHubUseEnvironments').Status | Should -Be 'Managed'
        ($ownership | Where-Object Path -eq 'd365Apps').Status | Should -Be 'Managed'
        ($ownership | Where-Object Path -eq 'd365Apps').Ownership | Should -Be 'Setup-managed'
        ($ownership | Where-Object Path -eq 'd365Apps').Description | Should -Match 'EXPORT fills omitted minimum versions'
        ($ownership | Where-Object Path -eq 'd365Apps[msdyn_SalesApp].futureProperty').Status | Should -Be 'Preserved'
        ($ownership | Where-Object Path -eq 'cloud').Status | Should -Be 'Managed'
        ($ownership | Where-Object Path -eq 'requiresDataverse').Status | Should -Be 'Managed'
        ($ownership | Where-Object Path -eq 'dataverseDependentModules').Status | Should -Be 'Preserved'
        ($ownership | Where-Object Path -eq 'cmrApps').Status | Should -Be 'Managed'
        ($ownership | Where-Object Path -eq 'cmrApps[contacts].customAppSetting').Status | Should -Be 'Preserved'
        @($ownership | Where-Object Path -eq 'cmrApps[contacts].connectionReferenceOverrides').Count | Should -Be 0
        @($ownership | Where-Object Path -eq 'cmrApps[contacts].appSettings').Count | Should -Be 0
        @($ownership | Where-Object Path -eq 'cmrApps[contacts].configurationFiles').Count | Should -Be 0
        ($ownership | Where-Object Path -eq 'cmrCliVersion').Status | Should -Be 'Managed'
        ($ownership | Where-Object Path -eq 'cmrNodeVersion').Status | Should -Be 'Managed'
        ($ownership | Where-Object Path -eq 'branches[main].customBranchSetting').Status | Should -Be 'Preserved'
        ($ownership | Where-Object Path -eq 'branches[main].buildValidation.legacyFlag').Status | Should -Be 'Preserved'
        ($ownership | Where-Object Path -eq 'solutions[Core].legacySetting').Status | Should -Be 'Preserved'
        ($ownership | Where-Object Path -eq 'solutions[Core].mappings[1].customMapping').Status | Should -Be 'Preserved'
        ($ownership | Where-Object Path -eq 'solutions[Core].codeSites[1].mystery').Status | Should -Be 'Preserved'
        @($ownership | Where-Object Path -eq 'solutions[Core].codeSites[1].dependsOn').Count | Should -Be 0
        @($ownership | Where-Object Path -eq 'solutions[Core].codeSites[1].path').Count | Should -Be 0
        ($ownership | Where-Object Path -eq 'solutions[Core].managedIdentities[contoso-keyvault].customIdentity').Status | Should -Be 'Preserved'
        ($ownership | Where-Object Path -eq 'solutions[Core].managedIdentities[contoso-keyvault].component.customComponent').Status | Should -Be 'Preserved'
        @($ownership | Where-Object Path -eq 'solutions[Core].managedIdentities[contoso-keyvault].name').Count | Should -Be 0
        @($ownership | Where-Object Path -eq 'solutions[Core].managedIdentities[contoso-keyvault].component.type').Count | Should -Be 0
        ($ownership | Where-Object Path -eq 'data[contact].unknownDataKey').Status | Should -Be 'Preserved'
        ($ownership | Where-Object Path -eq 'sharepointpnp.customPnpOption').Status | Should -Be 'Preserved'
        ($ownership | Where-Object Path -eq 'sharepointpnp.sets[Core#1].customSetOption').Status | Should -Be 'Preserved'
        @($ownership | Where-Object Path -eq 'sharepointpnp.siteUrlEnvironmentVariable').Count | Should -Be 0
        ($ownership | Where-Object Path -eq 'buildValidation.handEdited').Status | Should -Be 'Preserved'
        ($ownership | Where-Object Path -eq 'workarounds').Status | Should -Be 'Managed'
        ($ownership | Where-Object Path -eq 'workarounds.customWorkaround').Status | Should -Be 'Preserved'
        @($ownership | Where-Object Path -eq 'workarounds.agentFileAttachmentPaths').Count | Should -Be 0
        ($ownership | Where-Object Path -eq 'hooks.notAStage').Status | Should -Be 'Unsupported'
        ($ownership | Where-Object Path -eq 'mysteryKey').Status | Should -Be 'Unsupported'
        @($ownership | Where-Object Path -eq 'branches[main].developmentEnvironment').Count | Should -Be 0

        Get-SetupConfigurationOwnershipSummary -Ownership $ownership | Should -Match 'setup-managed'
        Get-SetupConfigurationOwnershipWarning -Configuration $config | Should -Match 'unsupported setting'
        Get-SetupConfigurationOwnershipWarning -Configuration $config -Suppressions @(
            @{ id = 'ALM-002'; scope = 'global'; reason = 'Accepted for migration.' }
        ) -UseExplicitSuppressions | Should -Be ''
    }

    It 'warns about a version-gated hook stage in configuration ownership' {
        $previousProfile = Get-Variable -Name SetupVersionProfile -Scope Script -ErrorAction SilentlyContinue
        try {
            $script:SetupVersionProfile = Resolve-AlmVersionProfile -Ref 'v1.37.1'
            $config = @{ hooks = @{ postDeployVerification = @('scripts/verify.ps1') } }
            $ownership = @(Get-SetupConfigurationOwnership -Configuration $config)
            @($ownership | Where-Object Path -eq 'hooks.postDeployVerification').Status | Should -Be 'Unsupported'
            Get-SetupConfigurationOwnershipWarning -Configuration $config | Should -Match 'postDeployVerification'
        }
        finally {
            if ($null -ne $previousProfile) {
                Set-Variable -Name SetupVersionProfile -Scope Script -Value $previousProfile.Value
            }
            else {
                Remove-Variable -Name SetupVersionProfile -Scope Script -ErrorAction SilentlyContinue
            }
        }
    }

    It 'preserves unknown branch properties when serializing setup settings' {
        $existing = @{
            branches = @{
                main = @{
                    customBranchSetting = 'keep'
                    buildValidation     = @{ legacyFlag = 'keep'; baselineRelease = '@PROD' }
                }
            }
        }
        $branchState = [pscustomobject]@{
            BranchName                            = 'main'
            DevEnvironmentConfiguration           = [pscustomobject]@{ ShortName = 'Dev-main' }
            DeploymentEnvironments                = @([pscustomobject]@{ ShortName = 'TEST' })
            BuildValidationEnabled                = $false
            BuildValidationEnvironmentName        = ''
            BuildValidationBaselineRelease        = ''
            BuildValidationEnvironmentConfiguration = $null
        }

        $settings = Get-AlmSetupConfiguration `
            -Provider GitHub `
            -Repository 'owner/shared' `
            -Ref 'main' `
            -BranchStates @($branchState) `
            -ExistingConfiguration $existing

        $settings.branches.main.customBranchSetting | Should -Be 'keep'
        $settings.branches.main.buildValidation.legacyFlag | Should -Be 'keep'
        $settings.branches.main.buildValidation.baselineRelease | Should -Be ''
    }

    It 'recognizes scheduled analysis as a managed branch property' {
        $ownership = @(Get-SetupConfigurationOwnership -Configuration @{
                branches = @{
                    main = @{
                        deploymentEnvironments = @('TEST')
                        scheduledAnalysisEnvironments = @('TEST')
                    }
                }
            })

        @($ownership | Where-Object Path -eq 'branches[main].scheduledAnalysisEnvironments').Count | Should -Be 0
    }

    It 'renders ownership in the console without throwing' {
        { Show-SetupConfigurationOwnership -Configuration @{ provider = 'GitHub'; mysteryKey = 1 } } | Should -Not -Throw
    }

    It 'renders ownership as a browser table block' {
        $script:ownershipBlocks = [System.Collections.Generic.List[object]]::new()
        Mock Get-SetupWebHost { [pscustomobject]@{ Server = $null } }
        Mock Add-SetupWebContentBlock { $script:ownershipBlocks.Add($Block) }
        Show-SetupConfigurationOwnership -Configuration @{ provider = 'GitHub'; mysteryKey = 1 }
        $script:ownershipBlocks[0].type | Should -Be 'table'
        $script:ownershipBlocks[0].rows.Count | Should -Be 1
        Remove-Variable -Name ownershipBlocks -Scope Script -ErrorAction SilentlyContinue
    }

    It 'reports unreadable ownership files as guidance instead of failing' {
        $path = Join-Path $TestDrive 'invalid-ownership.psd1'
        Set-Content -LiteralPath $path -Value '@{ broken = '
        { Show-SetupConfigurationOwnershipForPath -ConfigPath $path } | Should -Not -Throw
        { Show-SetupConfigurationOwnershipForPath -ConfigPath (Join-Path $TestDrive 'missing.psd1') } | Should -Not -Throw
    }

    It 'handles absent and malformed nested configuration' {
        @(Get-SetupConfigurationOwnership -Configuration $null).Count | Should -Be 0
        Get-SetupConfigurationOwnershipWarning -Configuration @{} | Should -BeNullOrEmpty
        $config = @{
            branches   = 'not-a-map'
            solutions  = @('string-entry')
            data       = @('table-name')
            dataJobs   = @{ maxParallel = 2; unknown = 1 }
            hooks      = @{ preDeploy = @(); unknownStage = @() }
            solutionCheck = @{ enabled = $true; unknownSetting = 1 }
        }
        $ownership = @(Get-SetupConfigurationOwnership -Configuration $config)
        @($ownership | Where-Object Path -eq 'dataJobs.unknown').Count | Should -Be 1
        @($ownership | Where-Object Path -eq 'solutionCheck.unknownSetting').Count | Should -Be 1
        @($ownership | Where-Object Path -eq 'hooks.unknownStage').Status | Should -Be @('Unsupported')
    }
}

Describe 'Legacy BUILD baseline tuning' {
    It 'reads and validates the legacy baseline fallback' {
        $settings = Get-SetupBuildExportTuningSettings -Config @{ buildValidation = @{ baselineRelease = '@TEST' } }
        $settings['buildValidation.baselineRelease'] | Should -Be '@TEST'

        { Test-SetupBuildExportTuningSettings -Settings ([ordered]@{ 'buildValidation.baselineRelease' = 'two words' }) } |
            Should -Throw '*must not contain whitespace*'
        Test-SetupBuildExportTuningSettings -Settings ([ordered]@{ 'buildValidation.baselineRelease' = '1.2.3' }) | Should -BeTrue
    }

    It 'updates the legacy baseline and preserves unknown siblings on reset' {
        $configPath = Join-Path $TestDrive ('baseline-' + [guid]::NewGuid().ToString('N') + '.psd1')
        Set-Content -LiteralPath $configPath -Value @'
@{
    buildValidation = @{
        baselineRelease = '@TEST'
        handEdited = 'keep'
    }
    unrelated = 'keep'
}
'@

        Set-AlmConfigBuildExportTuningInFile -ConfigPath $configPath -Settings ([ordered]@{ 'buildValidation.baselineRelease' = '@PROD' })
        $config = Import-PowerShellDataFile -LiteralPath $configPath
        $config.buildValidation.baselineRelease | Should -Be '@PROD'
        $config.buildValidation.handEdited | Should -Be 'keep'
        $config.unrelated | Should -Be 'keep'

        Set-AlmConfigBuildExportTuningInFile -ConfigPath $configPath -Settings ([ordered]@{})
        $config = Import-PowerShellDataFile -LiteralPath $configPath
        $config.buildValidation.ContainsKey('baselineRelease') | Should -BeFalse
        $config.buildValidation.handEdited | Should -Be 'keep'
    }
}

Describe 'Data entry advanced fields' {
    It 'edits filters, write behavior, deletion and parameter overrides' {
        $script:advancedMenuAnswers = [System.Collections.Generic.Queue[object]]::new()
        $script:advancedTextAnswers = [System.Collections.Generic.Queue[object]]::new()
        Mock Select-FromMenu {
            $answer = $script:advancedMenuAnswers.Dequeue()
            if ($answer -is [scriptblock]) { $answer = & $answer $Items }
            $indices = @(
                for ($index = 0; $index -lt @($Items).Count; $index++) {
                    if ([string]$Items[$index] -like "$answer*") { $index }
                }
            )
            if ($indices.Count -ne 1) { throw "Menu option '$answer' matched $($indices.Count) items in '$Title'." }
            return $indices[0]
        }
        Mock Read-TextWithDefault {
            if ($Prompt -like 'Filter values*' -or $Prompt -like 'Top records*') { return $script:advancedTextAnswers.Dequeue() }
            return $DefaultValue
        }
        Mock Read-MultilineText { $script:advancedTextAnswers.Dequeue() }

        foreach ($answer in @(
                'Filter values'
                'Active records only'
                'Active records only: $true'
                'Create/update behavior'
                'No create: '
                'No create: $true'
                'Custom deletion scriptblock'
                'Export parameter overrides'
                'Done'
            )) {
            $script:advancedMenuAnswers.Enqueue($answer)
        }
        foreach ($value in @(
                "@(@{ 'name:Like' = 'A%' })"
                '{ param($Records) $Records }'
                '@{ PageSize = 500 }'
            )) {
            $script:advancedTextAnswers.Enqueue($value)
        }

        $entry = @{ tableName = 'contact' }
        $result = Invoke-SetupDataAdvancedFieldEditor -Entry $entry -HelpDocRelativePath 'docs/config/alm-config.md' -HelpRef stable

        $result.filterValues[0]['name:Like'] | Should -Be 'A%'
        $result.activeOnly | Should -BeTrue
        $result.noCreate | Should -BeTrue
        $result.onDelete | Should -BeOfType ([scriptblock])
        $result.exportParameters.PageSize | Should -Be 500
    }

    It 'rejects an invalid match set without dropping the previous value' {
        $script:invalidMatchAnswers = [System.Collections.Generic.Queue[int]]::new()
        $script:invalidMatchAnswers.Enqueue(7) # Target matching
        $script:invalidMatchAnswers.Enqueue(16) # Done
        Mock Select-FromMenu { $script:invalidMatchAnswers.Dequeue() }
        Mock Read-MultilineText { 'this-is-not-a-value = = ' }
        $entry = @{ tableName = 'contact'; matchOn = @('name') }
        $result = Invoke-SetupDataAdvancedFieldEditor -Entry $entry -HelpDocRelativePath 'docs/config/alm-config.md' -HelpRef stable
        $result.matchOn | Should -Be @('name')
    }
}

Describe 'Configuration setting data values' {
    It 'parses scriptblocks and typed values without executing them' {
        Mock Read-MultilineText { '{ param($Context) $Context.HookType }' }
        $result = Read-SetupConfigurationSettingDataValue -Name 'customValue' -CurrentValue '$null' -HelpDocRelativePath 'docs/config/alm-config.md' -HelpRef stable
        $result.Changed | Should -BeTrue
        $result.Value | Should -BeOfType ([scriptblock])

        (ConvertFrom-AlmSetupPowerShellDataValue -Text '$true') | Should -BeTrue
        (ConvertFrom-AlmSetupPowerShellDataValue -Text '@(1, 2)') | Should -Be @(1, 2)
        Format-AlmSetupPowerShellDataValue -Value { param() 1 } | Should -Match '^\{'
    }
}

Describe 'SharePoint PnP setup configuration' {
    It 'uses the default URL variable and enables export for each set' {
        $configuration = Get-SetupSharePointPnpConfiguration -Config @{
            sharepointpnp = @{
                sets = @(@{ name = 'core'; path = 'sharepoint/core' })
            }
        }

        $configuration.SiteUrlEnvironmentVariable | Should -Be 'SHAREPOINT_SITE_URL'
        $configuration.Sets[0].export | Should -BeTrue
        (Get-SetupSharePointPnpMenuItems -Configuration $configuration).Count | Should -Be 3
    }

    It 'preserves a per-set variable override and explicit export opt-out' {
        $configuration = Get-SetupSharePointPnpConfiguration -Config @{
            sharepointpnp = @{
                siteUrlEnvironmentVariable = 'SHAREPOINT_SITE_URL'
                sets = @(@{
                        name = 'intranet'
                        path = 'sharepoint/intranet'
                        siteUrlEnvironmentVariable = 'INTRANET_SITE_URL'
                        export = $false
                    })
            }
        }

        $data = ConvertTo-SetupSharePointPnpData -Configuration $configuration
        $data.sets[0].siteUrlEnvironmentVariable | Should -Be 'INTRANET_SITE_URL'
        $data.sets[0].export | Should -BeFalse
    }

    It 'preserves unknown root properties and rejects unsafe names and variables' {
        $configuration = Get-SetupSharePointPnpConfiguration -Config @{
            sharepointpnp = @{
                siteUrlEnvironmentVariable = 'SHAREPOINT-SITE-URL'
                futureOption = 'preserve-me'
                sets = @(@{ name = '../outside'; path = 'sharepoint/site' })
            }
        }

        $data = ConvertTo-SetupSharePointPnpData -Configuration $configuration
        $data.futureOption | Should -Be 'preserve-me'
        $issues = @(Test-SetupSharePointPnpConfiguration -Configuration $configuration)
        $issues.Message | Should -Contain 'The default SharePoint site URL environment variable name is invalid.'
        $issues.Message | Should -Contain "PnP template set '../outside' must be a safe filename-compatible name."
    }

    It 'rejects duplicate names and invalid paths' {
        $configuration = [pscustomobject]@{
            SiteUrlEnvironmentVariable = 'SHAREPOINT_SITE_URL'
            Sets = @(
                [ordered]@{ name = 'core'; path = '..\outside'; siteUrlEnvironmentVariable = ''; export = $true }
                [ordered]@{ name = 'CORE'; path = 'sharepoint/core'; siteUrlEnvironmentVariable = ''; export = $true }
            )
        }

        $issues = @(Test-SetupSharePointPnpConfiguration -Configuration $configuration -RepositoryRoot $TestDrive)
        $issues.Message | Should -Contain "PnP template set name 'CORE' is duplicated."
        $issues.Message | Should -Contain "PnP template set 'core' must use a repository-relative path."
    }

    It 'trims set names while loading and rejects whitespace duplicates' {
        $configuration = Get-SetupSharePointPnpConfiguration -Config @{
            sharepointpnp = @{
                sets = @(
                    @{ name = ' core '; path = 'sharepoint/core' }
                    @{ name = 'CORE'; path = 'sharepoint/other' }
                )
            }
        }
        $configuration.Sets[0].name | Should -Be 'core'
        $issues = @(Test-SetupSharePointPnpConfiguration -Configuration $configuration -RepositoryRoot $TestDrive)
        $issues.Message | Should -Contain "PnP template set name 'CORE' is duplicated."
    }

    It 'rejects normalized paths shared by multiple export-enabled sets' {
        $configuration = [pscustomobject]@{
            SiteUrlEnvironmentVariable = 'SHAREPOINT_SITE_URL'
            Sets = @(
                [ordered]@{ name = 'first'; path = 'sharepoint/core'; siteUrlEnvironmentVariable = ''; export = $true }
                [ordered]@{ name = 'second'; path = 'sharepoint/./core/'; siteUrlEnvironmentVariable = ''; export = $true }
            )
        }

        $issues = @(Test-SetupSharePointPnpConfiguration -Configuration $configuration -RepositoryRoot $TestDrive)
        $issues.Message | Should -Contain "PnP export-enabled sets 'first' and 'second' share the same normalized path."

        $configuration.Sets[1].export = $false
        $issues = @(Test-SetupSharePointPnpConfiguration -Configuration $configuration -RepositoryRoot $TestDrive)
        @($issues | ForEach-Object { $_.Message }) |
            Should -Not -Contain "PnP export-enabled sets 'first' and 'second' share the same normalized path."
    }

    It 'rejects rooted paths without a repository root' {
        $configuration = [pscustomobject]@{
            SiteUrlEnvironmentVariable = 'SHAREPOINT_SITE_URL'
            Sets = @([ordered]@{
                name = 'core'
                path = [System.IO.Path]::GetFullPath('outside')
                siteUrlEnvironmentVariable = ''
                export = $true
            })
        }

        $issues = @(Test-SetupSharePointPnpConfiguration -Configuration $configuration)
        $issues.Message | Should -Contain "PnP template set 'core' must use a repository-relative path."
    }

    It 'adds a set through the focused setup subitem' {
        Mock Write-Section {}
        Mock Read-TextWithDefault {
            param($Prompt)
            switch -Wildcard ($Prompt) {
                '*name' { 'new-site' }
                '*path' { 'sharepoint/new-site' }
                default { '' }
            }
        }
        Mock Read-YesNo { $true }
        Mock Select-FromMenu { $null }

        $result = Invoke-SetupSharePointPnpEditor `
            -Configuration ([pscustomobject]@{
                SiteUrlEnvironmentVariable = 'SHAREPOINT_SITE_URL'
                Sets = @()
            }) `
            -InitialEditTarget ([pscustomobject]@{ Kind = 'Add' }) `
            -HelpDocRelativePath 'docs/config/alm-config.md' `
            -HelpRef 'main'

        $result.Configuration.Sets[0].name | Should -Be 'new-site'
        $result.Configuration.Sets[0].export | Should -BeTrue
    }

    It 'renders template sets in a table and removes one directly from its row' {
        Mock Write-Section {}
        $script:sharePointPnpEditorSections = @()
        $script:sharePointPnpEditorCall = 0
        Mock Select-FromMenu {
            param($Title, $Items, $MenuSections)
            if ($Title -eq 'SharePoint PnP templates') {
                $script:sharePointPnpEditorCall++
                if ($script:sharePointPnpEditorCall -eq 1) {
                    $script:sharePointPnpEditorSections = @($MenuSections)
                    return [pscustomobject]@{ Kind = 'RowAction'; Index = 1; Action = 'Remove' }
                }
                return [array]::IndexOf($Items, 'Done')
            }
            return $null
        }
        Mock Read-YesNo { $true }

        $configuration = [pscustomobject]@{
            SiteUrlEnvironmentVariable = 'SHAREPOINT_SITE_URL'
            Sets = @([ordered]@{
                    name = 'core'
                    path = 'sharepoint/core'
                    siteUrlEnvironmentVariable = ''
                    export = $true
                })
        }
        $result = Invoke-SetupSharePointPnpEditor `
            -Configuration $configuration `
            -HelpDocRelativePath 'docs/config/alm-config.md' `
            -HelpRef 'main'

        $script:sharePointPnpEditorSections[0].Layout | Should -Be 'Form'
        $script:sharePointPnpEditorSections[1].Columns | Should -Be @('#', 'Set', 'Repository path', 'Site URL variable', 'Export')
        $script:sharePointPnpEditorSections[1].Rows[0].Cells | Should -Be @('1', 'core', 'sharepoint/core', 'SHAREPOINT_SITE_URL', 'Yes')
        $script:sharePointPnpEditorSections[1].Rows[0].Actions[0].Name | Should -Be 'Remove'
        $result.Configuration.Sets | Should -BeNullOrEmpty
        $result.Changed | Should -BeTrue
        Should -Invoke Read-YesNo -Times 1 -Exactly
    }

    It 'removes a template set from its focused field form' {
        Mock Write-Section {}
        Mock Select-FromMenu {
            param($Title, $Items)
            if ($Title -like 'Edit template set*') { return [array]::IndexOf($Items, 'Remove template set') }
            return [array]::IndexOf($Items, 'Done')
        }
        Mock Read-YesNo { $true }

        $result = Invoke-SetupSharePointPnpEditor `
            -Configuration ([pscustomobject]@{
                SiteUrlEnvironmentVariable = 'SHAREPOINT_SITE_URL'
                Sets = @([ordered]@{
                        name = 'core'
                        path = 'sharepoint/core'
                        siteUrlEnvironmentVariable = ''
                        export = $true
                    })
            }) `
            -InitialEditTarget ([pscustomobject]@{ Kind = 'Set'; Index = 0 }) `
            -HelpDocRelativePath 'docs/config/alm-config.md' `
            -HelpRef 'main'

        $result.Configuration.Sets | Should -BeNullOrEmpty
        $result.Changed | Should -BeTrue
        Should -Invoke Read-YesNo -Times 1 -Exactly
    }

    It 'exits with Done and keeps editor changes' {
        Mock Write-Section {}
        Mock Read-TextWithDefault {
            param($Prompt, $DefaultValue, $PromptGuidanceLines, $PromptGuidanceDocRelativePath, $PromptGuidanceRef, [switch]$AllowEmpty)
            $null = @($PromptGuidanceLines, $PromptGuidanceDocRelativePath, $PromptGuidanceRef, $AllowEmpty)
            if ($Prompt -eq 'Default SharePoint site URL environment variable') { return 'CUSTOM_SHAREPOINT_SITE_URL' }
            return $DefaultValue
        }
        Mock Select-FromMenu {
            param($Title, $Items, $PromptGuidanceDocRelativePath, $PromptGuidanceRef, [switch]$PreserveExistingContent)
            $null = @($Title, $PromptGuidanceDocRelativePath, $PromptGuidanceRef, $PreserveExistingContent)
            [array]::IndexOf($Items, 'Done')
        }

        $configuration = [pscustomobject]@{
            SiteUrlEnvironmentVariable = 'SHAREPOINT_SITE_URL'
            Sets = @()
        }
        $subitems = @(Get-SetupSharePointPnpMenuItems -Configuration $configuration)
        $subitems.Label | Should -Not -Contain 'Done'

        $result = Invoke-SetupSharePointPnpEditor `
            -Configuration $configuration `
            -InitialEditTarget ([pscustomobject]@{ Kind = 'DefaultVariable' }) `
            -HelpDocRelativePath 'docs/config/alm-config.md' `
            -HelpRef 'main'

        $result.Changed | Should -BeTrue
        $result.Configuration.SiteUrlEnvironmentVariable | Should -Be 'CUSTOM_SHAREPOINT_SITE_URL'
        Should -Invoke Select-FromMenu -Times 1 -Exactly
    }

    It 'renames invalid and duplicate sets from their focused field form' {
        Mock Write-Section {}
        $script:requestedSharePointPnpSetName = 'safe-name'
        Mock Read-TextWithDefault {
            param($Prompt, $DefaultValue, $PromptGuidanceLines, $PromptGuidanceDocRelativePath, $PromptGuidanceRef, [switch]$AllowEmpty)
            $null = @($PromptGuidanceLines, $PromptGuidanceDocRelativePath, $PromptGuidanceRef, $AllowEmpty)
            if ($Prompt -eq 'Template set name') { return $script:requestedSharePointPnpSetName }
            return $DefaultValue
        }
        Mock Read-YesNo { $true }
        $script:sharePointSetFormCall = 0
        Mock Select-FromMenu {
            param($Title, $Items)
            if ($Title -like 'Edit template set*') {
                $script:sharePointSetFormCall++
                if ($script:sharePointSetFormCall % 2 -eq 1) { return 0 }
                return [array]::IndexOf($Items, 'Done')
            }
            return $null
        }

        $configuration = [pscustomobject]@{
            SiteUrlEnvironmentVariable = 'SHAREPOINT_SITE_URL'
            Sets = @(
                [ordered]@{ name = '../outside'; path = 'sharepoint/first'; siteUrlEnvironmentVariable = ''; export = $true }
                [ordered]@{ name = 'core'; path = 'sharepoint/core'; siteUrlEnvironmentVariable = ''; export = $true }
                [ordered]@{ name = 'CORE'; path = 'sharepoint/duplicate'; siteUrlEnvironmentVariable = ''; export = $true }
            )
        }
        $initialMenuItems = @(Get-SetupSharePointPnpMenuItems -Configuration $configuration)
        $initialMenuItems[1].Label | Should -Match '^Set 1 - \.\./outside:'
        $initialMenuItems[3].Target.Index | Should -Be 2

        $firstEdit = Invoke-SetupSharePointPnpEditor `
            -Configuration $configuration `
            -InitialEditTarget $initialMenuItems[1].Target `
            -HelpDocRelativePath 'docs/config/alm-config.md' `
            -HelpRef 'main'

        $script:requestedSharePointPnpSetName = 'renamed-core'
        $secondMenuItems = @(Get-SetupSharePointPnpMenuItems -Configuration $firstEdit.Configuration)
        $secondEdit = Invoke-SetupSharePointPnpEditor `
            -Configuration $firstEdit.Configuration `
            -InitialEditTarget $secondMenuItems[3].Target `
            -HelpDocRelativePath 'docs/config/alm-config.md' `
            -HelpRef 'main'

        $secondEdit.Configuration.Sets[0].name | Should -Be 'safe-name'
        $secondEdit.Configuration.Sets[1].name | Should -Be 'core'
        $secondEdit.Configuration.Sets[2].name | Should -Be 'renamed-core'
        $secondEdit.Issues | Should -HaveCount 0
    }
}

Describe 'Setup documentation source resolution' {
    BeforeEach {
        Remove-Variable -Name 'Alm4DataverseDocumentationRepository' -Scope Script -ErrorAction SilentlyContinue
        Remove-Variable -Name 'Alm4DataverseDocumentationRef' -Scope Script -ErrorAction SilentlyContinue
        Remove-Variable -Name 'ALM4DataverseRef' -Scope Script -ErrorAction SilentlyContinue
    }

    AfterEach {
        Remove-Variable -Name 'Alm4DataverseDocumentationRepository' -Scope Script -ErrorAction SilentlyContinue
        Remove-Variable -Name 'Alm4DataverseDocumentationRef' -Scope Script -ErrorAction SilentlyContinue
        Remove-Variable -Name 'ALM4DataverseRef' -Scope Script -ErrorAction SilentlyContinue
    }

    It 'falls back to the public repository and stable ref when no source is known' {
        Get-Alm4DataverseDocumentationRepository | Should -Be 'ALM4Dataverse/ALM4Dataverse'
        Get-Alm4DataverseDocumentationRef | Should -Be 'stable'
        Get-Alm4DataverseDocUrl -RelativePath '/docs\config' | Should -Be 'https://alm4dataverse.github.io/stable/config/'
    }

    It 'uses a custom fork repository and running ref, then updates after repository selection' {
        $script:ALM4DataverseRef = 'feature/setup-guide'
        Set-Alm4DataverseDocumentationSource -Repository 'contoso/ALM4Dataverse' -Ref $script:ALM4DataverseRef

        Get-Alm4DataverseDocumentationRepository | Should -Be 'contoso/ALM4Dataverse'
        Get-Alm4DataverseDocumentationRef | Should -Be 'feature/setup-guide'
        Get-Alm4DataverseDocUrl -RelativePath 'docs/setup/automated-setup.md' |
            Should -Be 'https://github.com/contoso/ALM4Dataverse/tree/feature/setup-guide/docs/setup/automated-setup.md'

        Set-Alm4DataverseDocumentationSource -Repository 'fabrikam/shared-alm' -Ref 'release/2026.12'
        Get-Alm4DataverseDocUrl -RelativePath 'docs/usage/deploying.md' |
            Should -Be 'https://github.com/fabrikam/shared-alm/tree/release/2026.12/docs/usage/deploying.md'
        Get-Alm4DataverseDocUrl -RelativePath 'docs/usage/deploying.md' -Repository 'explicit/fork' -Ref 'main' |
            Should -Be 'https://github.com/explicit/fork/tree/main/docs/usage/deploying.md'
    }

    It 'prefers the resolved documentation ref over the initial setup ref in prompt help links' {
        $script:ALM4DataverseRef = 'stable'
        Set-Alm4DataverseDocumentationSource -Repository 'contoso/ALM4Dataverse' -Ref 'main'

        Get-SetupPromptHelpUrl -DocRelativePath 'docs/setup/automated-setup.md' -Ref 'stable' |
            Should -Be 'https://github.com/contoso/ALM4Dataverse/tree/main/docs/setup/automated-setup.md'
        Get-SetupPromptHelpUrl -DocRelativePath 'docs/setup/automated-setup.md' -Ref 'release/1.x' |
            Should -Be 'https://github.com/contoso/ALM4Dataverse/tree/release/1.x/docs/setup/automated-setup.md'
    }

    It 'uses the setup ref fallback and validates explicit repository values' {
        $script:ALM4DataverseRef = 'v1.2.3'
        Get-Alm4DataverseDocumentationRef | Should -Be 'v1.2.3'
        Get-Alm4DataverseDocumentationRef -Ref 'explicit' | Should -Be 'explicit'
        Get-Alm4DataverseDocumentationRepository -Repository 'not-a-repository' | Should -Be 'ALM4Dataverse/ALM4Dataverse'
        Get-Alm4DataverseDocumentationRepository -Repository 'https://evil.example/owner/repo' | Should -Be 'ALM4Dataverse/ALM4Dataverse'

        Set-Alm4DataverseDocumentationSource -Repository 'contoso/ALM4Dataverse' -Ref 'main'
        Set-Alm4DataverseDocumentationSource -Repository 'evil.example/owner?next=1'
        Get-Alm4DataverseDocumentationRepository | Should -Be 'ALM4Dataverse/ALM4Dataverse'
        Get-Alm4DataverseDocumentationRef | Should -Be 'main'

        Set-Alm4DataverseDocumentationSource -Ref ''
        Get-Alm4DataverseDocumentationRef | Should -Be 'v1.2.3'
    }

    It 'encodes ref and path segments so values cannot inject URL structure' {
        Set-Alm4DataverseDocumentationSource -Repository 'contoso/ALM4Dataverse' -Ref 'feature/a#frag?query'
        Get-Alm4DataverseDocUrl -RelativePath 'docs/a b/c#d' |
            Should -Be 'https://github.com/contoso/ALM4Dataverse/tree/feature/a%23frag%3Fquery/docs/a%20b/c%23d'
    }

    It 'resolves a documentation repository from repository text, GitHub URL and local origin' {
        Resolve-Alm4DataverseDocumentationRepositoryFromSource -Source 'contoso/ALM4Dataverse' |
            Should -Be 'contoso/ALM4Dataverse'
        Resolve-Alm4DataverseDocumentationRepositoryFromSource -Source 'https://github.com/fabrikam/alm.git' |
            Should -Be 'fabrikam/alm'
        Resolve-Alm4DataverseDocumentationRepositoryFromSource -Source 'https://github.com/fabrikam/alm' |
            Should -Be 'fabrikam/alm'
        Resolve-Alm4DataverseDocumentationRepositoryFromSource -Source 'git@github.com:fabrikam/alm.git' |
            Should -Be 'fabrikam/alm'
        Resolve-Alm4DataverseDocumentationRepositoryFromSource -Source 'https://evil.example/github.com/fabrikam/alm' -Fallback 'fallback/repo' |
            Should -Be 'fallback/repo'
        Resolve-Alm4DataverseDocumentationRepositoryFromSource -Source 'https://github.com.evil.example/fabrikam/alm' -Fallback 'fallback/repo' |
            Should -Be 'fallback/repo'
        Resolve-Alm4DataverseDocumentationRepositoryFromSource -Source 'unrecognized' -Fallback 'fallback/repo' |
            Should -Be 'fallback/repo'
        Resolve-Alm4DataverseDocumentationRepositoryFromSource -Source 'unrecognized' -Fallback 'not valid' |
            Should -Be 'ALM4Dataverse/ALM4Dataverse'
        Resolve-Alm4DataverseDocumentationRepositoryFromSource -Source 'invalid/owner?next=1' |
            Should -Be 'ALM4Dataverse/ALM4Dataverse'

        $localRepository = Join-Path $TestDrive 'documentation-source-origin'
        New-Item -ItemType Directory -Path $localRepository -Force | Out-Null
        & git -C $localRepository init --quiet
        if ($LASTEXITCODE -ne 0) { throw 'Failed to initialize the documentation source test repository.' }
        & git -C $localRepository remote add origin 'https://github.com/contoso/local-fork.git'
        if ($LASTEXITCODE -ne 0) { throw 'Failed to add the documentation source test origin.' }
        Resolve-Alm4DataverseDocumentationRepositoryFromSource -Source $localRepository |
            Should -Be 'contoso/local-fork'
    }
}

Describe 'Setup Dataverse requirement' {
    BeforeEach {
        Mock Write-Section {}
        Mock Write-Host {}
    }

    It 'reads, validates, summarizes and synchronizes the Dataverse requirement' {
        $defaults = Get-SetupDataverseRequirementConfiguration -Config @{}
        $defaults.RequiresDataverse | Should -BeTrue
        (Get-SetupDataverseRequirementConfiguration -Config @{ requiresDataverse = $false }).RequiresDataverse | Should -BeFalse
        (Get-SetupDataverseRequirementConfiguration -Config @{ requiresDataverse = $null }).RequiresDataverse | Should -BeTrue
        { Get-SetupDataverseRequirementConfiguration -Config @{ requiresDataverse = 'no' } } |
            Should -Throw '*requiresDataverse must be `$true or `$false*'

        @(Test-SetupDataverseRequirementConfiguration -Configuration $defaults) | Should -BeNullOrEmpty
        $invalid = [pscustomobject]@{ RequiresDataverse = 'yes' }
        @(Test-SetupDataverseRequirementConfiguration -Configuration $invalid).Message | Should -Contain 'requiresDataverse must be $true or $false.'
        { Assert-SetupDataverseRequirementConfiguration -Configuration $defaults } | Should -Not -Throw
        { Assert-SetupDataverseRequirementConfiguration -Configuration $invalid } |
            Should -Throw 'Dataverse requirement configuration is invalid: requiresDataverse must be $true or $false.'

        Get-SetupDataverseRequirementDisplay -Configuration $defaults | Should -Be 'Yes'
        Get-SetupDataverseRequirementDisplay -Configuration ([pscustomobject]@{ RequiresDataverse = $false }) | Should -Be 'No'
        Get-SetupDataverseRequirementDisplay -Configuration ([pscustomobject]@{}) | Should -Be 'Yes'
        Get-SetupDataverseRequirementSummary -Configuration $defaults | Should -Be 'Requires Dataverse: Yes'
        Get-SetupDataverseRequirementSummary -Configuration ([pscustomobject]@{ RequiresDataverse = $false }) | Should -Be 'Requires Dataverse: No'
        Get-SetupDataverseRequirementSummary -Configuration ([pscustomobject]@{}) | Should -Be 'Requires Dataverse: Yes'

        $data = ConvertTo-SetupDataverseRequirementConfigurationData -Configuration ([pscustomobject]@{ RequiresDataverse = $false })
        $data.requiresDataverse | Should -BeFalse
        (ConvertTo-SetupDataverseRequirementConfigurationData -Configuration ([pscustomobject]@{})).requiresDataverse | Should -BeTrue
        $settings = [ordered]@{ REQUIRESDATAVERSE = $true; other = 'keep' }
        Set-SetupDataverseRequirementConfigurationSetting -Settings $settings -Configuration ([pscustomobject]@{ RequiresDataverse = $false })
        @($settings.Keys | Where-Object { $_ -ceq 'REQUIRESDATAVERSE' }).Count | Should -Be 0
        @($settings.Keys) | Should -Contain 'requiresDataverse'
        $settings.requiresDataverse | Should -BeFalse
        $settings.other | Should -Be 'keep'
    }

    It 'edits and cancels the Dataverse requirement from its own editor' {
        $script:requirementMenu = [System.Collections.Generic.Queue[object]]::new()
        foreach ($choice in @(0, 1)) { $script:requirementMenu.Enqueue($choice) }
        Mock Select-FromMenu { $script:requirementMenu.Dequeue() }
        Mock Read-YesNo { $false }
        $off = Invoke-SetupDataverseRequirementEditor `
            -Configuration (Get-SetupDataverseRequirementConfiguration -Config @{ requiresDataverse = $true }) `
            -HelpDocRelativePath 'docs/setup/dataverse-requirement.md' `
            -HelpRef 'test'
        $off.Changed | Should -BeTrue
        $off.Configuration.RequiresDataverse | Should -BeFalse
        @($off.Issues).Count | Should -Be 0

        $script:requirementMenu = [System.Collections.Generic.Queue[object]]::new()
        foreach ($choice in @(0, 1)) { $script:requirementMenu.Enqueue($choice) }
        Mock Read-YesNo { $true }
        $on = Invoke-SetupDataverseRequirementEditor `
            -Configuration (Get-SetupDataverseRequirementConfiguration -Config @{ requiresDataverse = $false }) `
            -HelpDocRelativePath 'docs/setup/dataverse-requirement.md' `
            -HelpRef 'test'
        $on.Configuration.RequiresDataverse | Should -BeTrue
        $on.Changed | Should -BeTrue

        Mock Select-FromMenu { $null }
        $cancelled = Invoke-SetupDataverseRequirementEditor `
            -Configuration (Get-SetupDataverseRequirementConfiguration -Config @{}) `
            -HelpDocRelativePath 'docs/setup/dataverse-requirement.md' `
            -HelpRef 'test'
        $cancelled.Changed | Should -BeFalse
        $cancelled.Configuration.RequiresDataverse | Should -BeTrue
    }

    It 'builds a draft configuration and reports the ALM-044 warning for configured dependent settings' {
        $defaults = [pscustomobject]@{
            DataverseDependentModules = @('solutions', 'd365Apps', 'data', 'organizationSettings', 'modules', 'securityAssignments')
        }
        $baseConfiguration = @{
            solutions            = @(@{ name = 'Example' })
            d365Apps             = @(@{ uniqueName = 'msdyn_SalesApp' })
            data                 = @()
            organizationSettings = @{ iscustomcontrolsincanvasappsenabled = $true }
            hooks                = @{}
        }
        $state = [pscustomobject]@{
            DataverseRequirement  = [pscustomobject]@{ RequiresDataverse = $false }
            ConfigurationSettings = [ordered]@{ warningSuppressions = @() }
            SolutionResult        = [pscustomobject]@{ Solutions = @(@{ name = 'Example' }) }
            D365Apps              = @(@{ uniqueName = 'msdyn_SalesApp' })
            DataEntries           = @()
            ClassicPowerPagesSites = @()
            Modules               = [pscustomobject]@{ Modules = @() }
            SecurityAssignments   = [ordered]@{
                securityRoles          = @()
                columnSecurityProfiles = @()
                teamMemberships        = @()
                excludeEnvironments    = @()
                maxParallel            = 1
            }
        }

        $draft = Get-SetupDataverseRequirementDiagnosticConfiguration -BaseConfiguration $baseConfiguration -WizardState $state
        $warning = Get-SetupDataverseRequirementWarning -Configuration $draft -Defaults $defaults
        $warning | Should -Match '^\[ALM-044\]'
        $warning | Should -Match 'solutions, d365Apps, organizationSettings'
        $warning | Should -Not -Match 'securityAssignments'
        $warning | Should -Not -Match 'cmrApps'

        $suppressed = Get-SetupDataverseRequirementWarning `
            -Configuration $draft `
            -Suppressions @(@{ id = 'ALM-044'; scope = 'global'; reason = 'Accepted.' }) `
            -Defaults $defaults
        $suppressed | Should -Be ''

        $state.DataverseRequirement = [pscustomobject]@{ RequiresDataverse = $true }
        $enabledDraft = Get-SetupDataverseRequirementDiagnosticConfiguration -BaseConfiguration $baseConfiguration -WizardState $state
        Get-SetupDataverseRequirementWarning -Configuration $enabledDraft -Defaults $defaults | Should -Be ''

        $state.DataverseRequirement = [pscustomobject]@{ RequiresDataverse = $false }
        $state.ConfigurationSettings['organizationSettings'] = [ordered]@{}
        $state.SolutionResult = [pscustomobject]@{ Solutions = @() }
        $state.D365Apps = @()
        $state.Modules = [pscustomobject]@{ Modules = @(@{ type = 'bicep'; path = 'infrastructure/main.bicep' }) }
        $state.SecurityAssignments = [ordered]@{
            securityRoles          = @(@{ mode = 'Add'; roles = @('System Administrator'); principal = @{ type = 'User'; name = 'user@example.com' } })
            columnSecurityProfiles = @()
            teamMemberships        = @()
            excludeEnvironments    = @()
            maxParallel            = 1
        }
        $moduleDraft = Get-SetupDataverseRequirementDiagnosticConfiguration -BaseConfiguration $baseConfiguration -WizardState $state
        $moduleWarning = Get-SetupDataverseRequirementWarning -Configuration $moduleDraft -Defaults $defaults
        $moduleWarning | Should -Match 'modules, securityAssignments'
        $moduleWarning | Should -Not -Match 'solutions'

        $state.Modules = [pscustomobject]@{ Modules = @() }
        $state.SecurityAssignments = [ordered]@{
            securityRoles          = @()
            columnSecurityProfiles = @()
            teamMemberships        = @()
            excludeEnvironments    = @('DEV')
            maxParallel            = 1
        }
        $exclusionDraft = Get-SetupDataverseRequirementDiagnosticConfiguration -BaseConfiguration $baseConfiguration -WizardState $state
        $exclusionWarning = Get-SetupDataverseRequirementWarning -Configuration $exclusionDraft -Defaults $defaults
        $exclusionWarning | Should -Match 'securityAssignments'
        $exclusionWarning | Should -Not -Match 'modules'
    }
}

Describe 'Setup CMR configuration' {
    BeforeEach {
        Mock Write-Section {}
        Mock Write-Host {}
    }

    It 'reads CMR settings, normalizes apps and rejects invalid shapes' {
        $defaults = Get-SetupCmrConfiguration -Config @{}
        $defaults.PSObject.Properties.Name | Should -Not -Contain 'RequiresDataverse'
        $defaults.CmrCliVersion | Should -BeNullOrEmpty
        $defaults.CmrNodeVersion | Should -BeNullOrEmpty
        @($defaults.Apps).Count | Should -Be 0

        $configuration = Get-SetupCmrConfiguration -Config @{
            cmrCliVersion     = '1.2.3'
            cmrNodeVersion    = '24.24.0'
            cmrApps           = @(
                'contacts'
                @{
                    key               = 'portal'
                    sourceNamePattern = '^Customer Portal(?: \(Legacy\))?$'
                    displayName       = 'Customer Portal - $(ALM_ENVIRONMENT_NAME)'
                    deploymentMode    = 'source'
                    customProperty    = 'keep'
                    roleAssignments   = @(
                        @{ role = 'MicrosoftAppReader'; principals = 'alice@example.com'; customRule = 'keep' }
                    )
                }
            )
        }

        $configuration.CmrCliVersion | Should -Be '1.2.3'
        @($configuration.Apps)[0].key | Should -Be 'contacts'
        @($configuration.Apps)[1].sourceNamePattern | Should -Be '^Customer Portal(?: \(Legacy\))?$'
        @($configuration.Apps)[1].displayName | Should -Be 'Customer Portal - $(ALM_ENVIRONMENT_NAME)'
        @($configuration.Apps)[1].customProperty | Should -Be 'keep'
        @(@($configuration.Apps)[1].roleAssignments)[0].customRule | Should -Be 'keep'
        @(@($configuration.Apps)[1].roleAssignments)[0].principals | Should -Be @('alice@example.com')

        { Get-SetupCmrConfiguration -Config @{ cmrApps = @{} } } | Should -Throw '*cmrApps must be an array*'
        { Get-SetupCmrConfiguration -Config @{ cmrApps = @(42) } } | Should -Throw '*must be an app key string or a hashtable*'
        { Get-SetupCmrConfiguration -Config @{ cmrApps = @(@{ roleAssignments = 'bad' }) } } | Should -Throw '*roleAssignments must be an array*'
        { Get-SetupCmrConfiguration -Config @{ cmrApps = @(@{ roleAssignments = @('bad') }) } } | Should -Throw '*roleAssignments rule 1 must be a hashtable*'
    }

    It 'derives per-environment CMR prerequisites from configuration and exported source metadata' {
        $dataverseConfiguration = Get-SetupCmrConfiguration -Config @{
            cmrApps = @(@{
                    key               = 'contacts'
                    sourceNamePattern = '^Contacts$'
                    displayName       = 'Contacts - $(CMR_SUFFIX)'
                    roleAssignments   = @(@{ role = 'MicrosoftAppReader'; principals = @('alice@example.com', '$(CMR_READERS)') })
                })
        }
        $dataverseRequirements = @(Get-SetupCmrRuntimeValueRequirement -Configuration $dataverseConfiguration -RepositoryRoot $TestDrive)
        $dataverseRequirements.RuntimeName | Should -Not -Contain 'POWER_PLATFORM_ENVIRONMENT_ID'
        $dataverseRequirements.RuntimeName | Should -Contain 'CMR_READERS'
        $dataverseRequirements.RuntimeName | Should -Contain 'CMR_SUFFIX'
        ($dataverseRequirements | Where-Object RuntimeName -eq 'CMR_READERS').PassAsSecret | Should -BeTrue
        ($dataverseRequirements | Where-Object RuntimeName -eq 'CMR_READERS').AllowSecret | Should -BeTrue
        ($dataverseRequirements | Where-Object RuntimeName -eq 'CMR_SUFFIX').DisplayName | Should -Match 'Display name placeholder'

        $repoRoot = Join-Path $TestDrive 'cmr-prerequisite-repo'
        $sourcePath = Join-Path $repoRoot (Join-Path 'cmr-apps' 'contacts')
        New-Item -ItemType Directory -Path $sourcePath -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $sourcePath 'ms.config.json') -Value (@{
                appId                = '11111111-2222-3333-4444-555555555555'
                connectionReferences = @{
                    'shared-ref'    = @{ id = '/providers/Microsoft.PowerApps/apis/shared_office365'; displayName = 'Office'; sharedConnectionId = 'source-id' }
                    'credentialref' = @{ id = '/providers/Microsoft.PowerApps/apis/shared_commondataserviceforapps'; displayName = 'Dataverse' }
                }
            } | ConvertTo-Json -Depth 10)
        $offlineConfiguration = Get-SetupCmrConfiguration -Config @{
            requiresDataverse = $false
            cmrApps           = @(
                @{
                    key               = 'contacts'
                    sourceNamePattern = '^Contacts$'
                    deploymentMode    = 'source'
                    roleAssignments   = @(
                        @{ role = 'MicrosoftAppReader'; principals = @('$(CMR_READERS)', '$(CMR_READERS | upcase)', 'bob@example.com') }
                        @{ role = 'RepositoryContributor'; principals = @('$(CMR_ADMINS)') }
                    )
                }
            )
        }
        $requirements = @(Get-SetupCmrRuntimeValueRequirement -Configuration $offlineConfiguration -RepositoryRoot $repoRoot)
        $requirements.RuntimeName | Should -Not -Contain 'POWER_PLATFORM_ENVIRONMENT_ID'
        $requirements.RuntimeName | Should -Contain 'CMR_READERS'
        $requirements.RuntimeName | Should -Contain 'CMR_ADMINS'
        $requirements.RuntimeName | Should -Contain 'CMR_CONNECTION_REF_contacts'
        @($requirements | Where-Object RuntimeName -eq 'CMR_READERS').Count | Should -Be 1
        @($requirements | Where-Object RuntimeName -eq 'CMR_CONNECTION_REF_contacts').Count | Should -Be 1
        @($requirements | Where-Object RuntimeName -eq 'CMR_CONNECTION_REF_contacts').DisplayName | Should -Be "CMR target connection IDs for app 'contacts' (JSON object keyed by connection reference name)"

        $combined = @(Get-SetupCombinedRuntimeValueRequirement -SolutionData ([pscustomobject]@{
                    RuntimeValueRequirements = @([pscustomobject]@{ RuntimeName = 'CMR_READERS'; Kind = 'Environment variable'; DisplayName = 'Existing'; IsSensitive = $false })
                }) -CmrConfiguration $offlineConfiguration -RepositoryRoot $repoRoot)
        @($combined | Where-Object RuntimeName -eq 'CMR_READERS').Count | Should -Be 1
        ($combined | Where-Object RuntimeName -eq 'CMR_READERS').DisplayName | Should -Be 'Existing'
        $combined.RuntimeName | Should -Contain 'CMR_CONNECTION_REF_contacts'

        $environmentWithConnection = [pscustomobject]@{ ShortName = 'TEST'; DataverseRuntimeValues = @{} }
        @(Get-SetupMissingDataverseRuntimeValueName -EnvironmentConfiguration $environmentWithConnection -Requirements $requirements) |
            Should -Contain 'CMR_CONNECTION_REF_contacts'
        Update-SetupDataverseRuntimeValueState -EnvironmentConfiguration $environmentWithConnection -RuntimeName 'CMR_CONNECTION_REF_contacts' -Value '{"shared-ref":"target-connection-id"}' -IsConfigured:$true -IsSensitive:$false
        @(Get-SetupMissingDataverseRuntimeValueName -EnvironmentConfiguration $environmentWithConnection -Requirements $requirements) |
            Should -Not -Contain 'CMR_CONNECTION_REF_contacts'

        Get-SetupCmrConfigurationWarning -Configuration $offlineConfiguration -RepositoryRoot $repoRoot | Should -Be ''
        $missingWarning = Get-SetupCmrConfigurationWarning -Configuration $offlineConfiguration -RepositoryRoot $TestDrive
        $missingWarning | Should -Match 'cmr-apps/contacts/ms\.config\.json'
        Set-Content -LiteralPath (Join-Path $sourcePath 'ms.config.json') -Value '{ not valid json'
        Get-SetupCmrConfigurationWarning -Configuration $offlineConfiguration -RepositoryRoot $repoRoot | Should -Match 'could not be read'
        @(Get-SetupCmrRuntimeValueRequirement -Configuration $offlineConfiguration -RepositoryRoot $repoRoot).RuntimeName | Should -Not -Contain 'CMR_CONNECTION_REF_contacts'
        $withoutApps = Get-SetupCmrConfiguration -Config @{}
        @(Get-SetupCmrRuntimeValueRequirement -Configuration $withoutApps -RepositoryRoot $TestDrive).Count | Should -Be 0
    }

    It 'validates CMR versions, apps, modes and role assignment rules' {
        $validConfiguration = Get-SetupCmrConfiguration -Config @{
            cmrCliVersion  = '1.2.0'
            cmrNodeVersion = 'v24'
            cmrApps        = @(
                @{
                    key               = 'contacts'
                    sourceNamePattern = '^Contacts(?: \(Legacy\))?$'
                    displayName       = 'Contacts - $(ALM_ENVIRONMENT_NAME)'
                    deploymentMode    = 'source'
                    roleAssignments   = @(
                        @{ role = 'MicrosoftAppReader'; principals = @('alice@example.com', 'aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee') }
                        @{ role = 'RepositoryContributor'; principals = @('$(CONTOSO_CMR_READERS)', 'bob@example.com') }
                    )
                }
            )
        }
        @(Test-SetupCmrConfiguration -Configuration $validConfiguration) | Should -BeNullOrEmpty
        { Assert-SetupCmrConfiguration -Configuration $validConfiguration } | Should -Not -Throw

        $invalidConfiguration = [pscustomobject]@{
            CmrCliVersion     = 'not-a-version'
            CmrNodeVersion    = 'node'
            Apps              = @(
                [ordered]@{ key = 'bad key!'; sourceNamePattern = '['; deploymentMode = 'bad' }
                [ordered]@{
                    key               = 'duplicate'
                    sourceNamePattern = '^Contacts$'
                    deploymentMode    = 'artifact'
                    displayName       = 'Duplicate'
                    roleAssignments   = @(
                        @{ role = 'MicrosoftAppReader'; principals = @('ok@example.com'); extra = 'bad' }
                        @{ role = 'RepositoryContributor'; principals = @('ok@example.com') }
                        @{ role = 'MicrosoftAppReader'; principals = @('not a principal') }
                    )
                }
                [ordered]@{
                    key               = 'DUPLICATE'
                    sourceNamePattern = 42
                    deploymentMode    = 'artifact'
                    displayName       = 'Duplicate'
                    roleAssignments   = @(
                        @{ role = 'MicrosoftAppReader'; principals = @('not a principal') }
                        @{ role = 'OtherRole'; principals = @('alice@example.com') }
                        @{ role = 'MicrosoftAppContributor'; principals = 42 }
                        @{ role = 'MicrosoftAppOwner' }
                    )
                }
                [ordered]@{
                    key             = ''
                    displayName     = 42
                    roleAssignments = 'bad'
                }
                [ordered]@{
                    key            = 'customer-contacts'
                    deploymentMode = 'artifact'
                }
                [ordered]@{
                    key            = 'customer_contacts'
                    deploymentMode = 'artifact'
                }
            )
        }
        $issues = @(Test-SetupCmrConfiguration -Configuration $invalidConfiguration)
        ($issues.Message -join "`n") | Should -Match "cmrCliVersion 'not-a-version' is invalid"
        ($issues.Message -join "`n") | Should -Match "cmrNodeVersion 'node' is invalid"
        ($issues.Message -join "`n") | Should -Match 'must specify a valid key'
        ($issues.Message -join "`n") | Should -Match 'is not a valid regular expression'
        ($issues.Message -join "`n") | Should -Match 'sourceNamePattern must be a string'
        ($issues.Message -join "`n") | Should -Match "deploymentMode must be 'artifact' or 'source'"
        ($issues.Message -join "`n") | Should -Match "CMR displayName 'Duplicate' is duplicated"
        ($issues.Message -join "`n") | Should -Match 'displayName must be a string'
        ($issues.Message -join "`n") | Should -Match "CMR app key 'DUPLICATE' is duplicated"
        ($issues.Message -join "`n") | Should -Match "CMR app keys 'customer-contacts' and 'customer_contacts' both use provider variable 'CMR_CONNECTION_REF_customer_contacts'"
        ($issues.Message -join "`n") | Should -Match 'has unknown properties: extra'
        ($issues.Message -join "`n") | Should -Match "repository role 'RepositoryContributor' with artifact deploymentMode"
        ($issues.Message -join "`n") | Should -Match 'more than once'
        ($issues.Message -join "`n") | Should -Match 'must use an actual platform role name'
        ($issues.Message -join "`n") | Should -Match 'principals must be a string or an array'
        ($issues.Message -join "`n") | Should -Match 'must specify principals'
        ($issues.Message -join "`n") | Should -Match "principal 'not a principal' must be"
        ($issues.Message -join "`n") | Should -Match 'roleAssignments must be an array'
        { Assert-SetupCmrConfiguration -Configuration $invalidConfiguration } | Should -Throw 'CMR configuration is invalid:*'

        $ruleErrors = @(
            @{ role = ''; principals = @() }
            @{ role = 'MicrosoftAppReader'; principals = @(@{ name = 'object' }) }
            @{ role = 'MicrosoftAppReader'; principals = @('') }
        )
        foreach ($rule in $ruleErrors) {
            $candidate = [pscustomobject]@{ Apps = @([ordered]@{ key = 'contacts'; sourceNamePattern = '^Contacts$'; roleAssignments = @($rule) }) }
            @(Test-SetupCmrConfiguration -Configuration $candidate).Count | Should -BeGreaterThan 0
        }
    }

    It 'formats CMR versions and summaries and synchronizes edited settings' {
        Get-SetupCmrVersionDisplay -Value $null -Default '1.2.0' | Should -Be 'shared default (1.2.0)'
        Get-SetupCmrVersionDisplay -Value '' -Default '1.2.0' | Should -Be 'latest stable'
        Get-SetupCmrVersionDisplay -Value ' 24 ' -Default '24.24.0' | Should -Be '24'
        Get-SetupCmrVersionDisplay -Value $null -Default '' | Should -Be 'not set'
        $summary = Get-SetupCmrSummary -Configuration (Get-SetupCmrConfiguration -Config @{ cmrApps = @('contacts') }) -Defaults ([pscustomobject]@{ CmrCliVersion = '1.2.0'; CmrNodeVersion = '24.24.0' })
        $summary | Should -Match '1 CMR app\(s\); CLI shared default \(1.2.0\); Node shared default \(24.24.0\)'

        $configuration = Get-SetupCmrConfiguration -Config @{
            cmrCliVersion  = '1.2.3'
            cmrNodeVersion = '24.24.0'
            cmrApps        = @(@{
                    key               = 'contacts'
                    sourceNamePattern = '^Contacts$'
                    displayName       = 'Contacts - $(ALM_ENVIRONMENT_NAME)'
                    custom            = 'keep'
                    roleAssignments   = @(@{ role = 'MicrosoftAppReader'; principals = @('alice@example.com') })
                })
        }
        $data = ConvertTo-SetupCmrConfigurationData -Configuration $configuration
        $data.Contains('requiresDataverse') | Should -BeFalse
        $data.cmrApps[0].custom | Should -Be 'keep'
        $data.cmrApps[0].displayName | Should -Be 'Contacts - $(ALM_ENVIRONMENT_NAME)'
        $data.cmrApps[0].roleAssignments[0].principals | Should -Be @('alice@example.com')

        $settings = [ordered]@{ REQUIRESDATAVERSE = $false; other = 'keep'; CMRAPPS = @(); 'cmrCliVersion' = 'old'; 'cmrNodeVersion' = 'old' }
        Set-SetupCmrConfigurationSetting -Settings $settings -Configuration $configuration
        @($settings.Keys | Where-Object { $_ -ceq 'REQUIRESDATAVERSE' }).Count | Should -Be 1
        $settings.REQUIRESDATAVERSE | Should -BeFalse
        @($settings.Keys | Where-Object { $_ -ceq 'CMRAPPS' }).Count | Should -Be 0
        $settings.other | Should -Be 'keep'
        $settings.cmrCliVersion | Should -Be '1.2.3'
        $settings.cmrNodeVersion | Should -Be '24.24.0'
        @($settings.cmrApps).Count | Should -Be 1

        $messages = [System.Collections.Generic.List[string]]::new()
        Mock Write-Host { param($Object); $messages.Add([string]$Object) }
        Show-SetupCmrConfigurationTable -Configuration $configuration -Defaults ([pscustomobject]@{ CmrCliVersion = '1.2.0'; CmrNodeVersion = '24.24.0' })
        ($messages -join "`n") | Should -Not -Match 'Requires Dataverse'
        ($messages -join "`n") | Should -Match 'App contacts \[artifact\] -> Contacts - \$\(ALM_ENVIRONMENT_NAME\) with 1 role assignment rule'
        Show-SetupCmrConfigurationTable -Configuration (Get-SetupCmrConfiguration -Config @{}) -Defaults $null
    }

    It 'edits CMR runtime versions in the main editor' {
        $menuQueue = [System.Collections.Generic.Queue[object]]::new()
        foreach ($choice in @(0, 1, 3)) { $menuQueue.Enqueue($choice) }
        $textQueue = [System.Collections.Generic.Queue[string]]::new()
        foreach ($text in @('1.2.3', '24.24.0')) { $textQueue.Enqueue($text) }
        Mock Select-FromMenu { $menuQueue.Dequeue() }
        Mock Read-TextWithDefault { $textQueue.Dequeue() }

        $result = Invoke-SetupCmrEditor `
            -Configuration (Get-SetupCmrConfiguration -Config @{}) `
            -Defaults ([pscustomobject]@{ CmrCliVersion = '1.2.0'; CmrNodeVersion = '24.24.0' }) `
            -HelpDocRelativePath 'docs/usage/copilot-managed-runtime-apps.md' `
            -HelpRef 'test'

        $result.Changed | Should -BeTrue
        $result.Configuration.PSObject.Properties.Name | Should -Not -Contain 'RequiresDataverse'
        $result.Configuration.CmrCliVersion | Should -Be '1.2.3'
        $result.Configuration.CmrNodeVersion | Should -Be '24.24.0'
        @($result.Issues).Count | Should -Be 0
    }

    It 'resets CMR runtime versions and returns unchanged when the editor is cancelled' {
        $configuration = Get-SetupCmrConfiguration -Config @{ cmrCliVersion = '1.2.3'; cmrNodeVersion = '24.24.0' }
        $menuQueue = [System.Collections.Generic.Queue[object]]::new()
        foreach ($choice in @(0, 1, 3)) { $menuQueue.Enqueue($choice) }
        Mock Select-FromMenu { $menuQueue.Dequeue() }
        Mock Read-TextWithDefault { '--reset--' }

        $result = Invoke-SetupCmrEditor -Configuration $configuration -HelpDocRelativePath 'docs/usage/copilot-managed-runtime-apps.md' -HelpRef 'test'
        $result.Configuration.CmrCliVersion | Should -BeNullOrEmpty
        $result.Configuration.CmrNodeVersion | Should -BeNullOrEmpty
        $result.Changed | Should -BeTrue

        Mock Select-FromMenu { $null }
        $unchanged = Invoke-SetupCmrEditor -Configuration $configuration -HelpDocRelativePath 'docs/usage/copilot-managed-runtime-apps.md' -HelpRef 'test'
        $unchanged.Changed | Should -BeFalse
        @($unchanged.Configuration.Apps).Count | Should -Be 0
    }

    It 'adds a CMR app from the initial edit target and rejects invalid input' {
        $newKey = 'portal'
        Mock Select-FromMenu {
            if ($Title -eq 'CMR deployment mode') { return 1 }
            return 4
        }
        $script:addAnswers = @{
            'CMR app key' = $newKey
            'Source app display name pattern' = '^Customer Portal(?: \(Legacy\))?$'
            'Display name template' = 'Portal - $(ALM_ENVIRONMENT_NAME)'
        }
        Mock Read-TextWithDefault {
            foreach ($pattern in $script:addAnswers.Keys) {
                if ($Prompt -match [regex]::Escape($pattern)) { return $script:addAnswers[$pattern] }
            }
            return ''
        }

        $result = Invoke-SetupCmrEditor `
            -Configuration (Get-SetupCmrConfiguration -Config @{}) `
            -InitialEditTarget ([pscustomobject]@{ Kind = 'AddApp' }) `
            -HelpDocRelativePath 'docs/usage/copilot-managed-runtime-apps.md' `
            -HelpRef 'test'

        $result.Changed | Should -BeTrue
        @($result.Configuration.Apps).Count | Should -Be 1
        $result.Configuration.Apps[0].key | Should -Be $newKey
        $result.Configuration.Apps[0].sourceNamePattern | Should -Be '^Customer Portal(?: \(Legacy\))?$'
        $result.Configuration.Apps[0].deploymentMode | Should -Be 'source'
        $result.Configuration.Apps[0].displayName | Should -Be 'Portal - $(ALM_ENVIRONMENT_NAME)'

        $script:addAttempts = [System.Collections.Generic.Queue[string]]::new()
        $script:addAttempts.Enqueue('not a key')
        Mock Read-TextWithDefault { $script:addAttempts.Dequeue() }
        Mock Select-FromMenu {
            if ($Title -eq 'CMR deployment mode') { return 0 }
            return 3
        }
        $invalidAttempt = Invoke-SetupCmrEditor `
            -Configuration (Get-SetupCmrConfiguration -Config @{}) `
            -InitialEditTarget ([pscustomobject]@{ Kind = 'AddApp' }) `
            -HelpDocRelativePath 'docs/usage/copilot-managed-runtime-apps.md' `
            -HelpRef 'test'
        $invalidAttempt.Changed | Should -BeFalse
        @($invalidAttempt.Configuration.Apps).Count | Should -Be 0

        $script:addAttempts.Enqueue($newKey)
        $script:addAttempts.Enqueue('[')
        Mock Select-FromMenu {
            if ($Title -eq 'CMR deployment mode') { return 0 }
            return 3
        }
        $invalidPatternAttempt = Invoke-SetupCmrEditor `
            -Configuration (Get-SetupCmrConfiguration -Config @{}) `
            -InitialEditTarget ([pscustomobject]@{ Kind = 'AddApp' }) `
            -HelpDocRelativePath 'docs/usage/copilot-managed-runtime-apps.md' `
            -HelpRef 'test'
        $invalidPatternAttempt.Changed | Should -BeFalse
        @($invalidPatternAttempt.Configuration.Apps).Count | Should -Be 0

        $script:addAttempts.Enqueue($newKey)
        Mock Select-FromMenu {
            if ($Title -eq 'CMR deployment mode') { return 0 }
            return 4
        }
        $duplicateAttempt = Invoke-SetupCmrEditor `
            -Configuration (Get-SetupCmrConfiguration -Config @{ cmrApps = @(@{ key = $newKey; sourceNamePattern = '^Portal$' }) }) `
            -InitialEditTarget ([pscustomobject]@{ Kind = 'AddApp' }) `
            -HelpDocRelativePath 'docs/usage/copilot-managed-runtime-apps.md' `
            -HelpRef 'test'
        $duplicateAttempt.Changed | Should -BeFalse
        @($duplicateAttempt.Configuration.Apps).Count | Should -Be 1
    }

    It 'edits app key, source pattern, display name, and an existing role rule in the app editor' {
        $configuration = Get-SetupCmrConfiguration -Config @{
            cmrApps = @(@{
                    key               = 'contacts'
                    sourceNamePattern = '^Old Contacts$'
                    displayName       = 'Old Target'
                    roleAssignments   = @(@{ role = 'MicrosoftAppReader'; principals = @('alice@example.com') })
                })
        }
        $mainQueue = [System.Collections.Generic.Queue[object]]::new()
        foreach ($choice in @(2, 4)) { $mainQueue.Enqueue($choice) }
        $appQueue = [System.Collections.Generic.Queue[object]]::new()
        foreach ($choice in @('Key', 'SourceNamePattern', 'DisplayName', 'Rule', 'Done')) { $appQueue.Enqueue($choice) }
        Mock Select-FromMenu {
            if ($Title -eq 'Copilot Managed Runtime apps') { return $mainQueue.Dequeue() }
            if ($Title -like "CMR app '*'") {
                $choice = $appQueue.Dequeue()
                switch ($choice) {
                    'Key' { return @($Items | ForEach-Object { $_.ToString() }) | Where-Object { $_ -like 'Key:*' } | ForEach-Object { [array]::IndexOf($Items, $_) } | Select-Object -First 1 }
                    'SourceNamePattern' { return @($Items | ForEach-Object { $_.ToString() }) | Where-Object { $_ -like 'Source name pattern:*' } | ForEach-Object { [array]::IndexOf($Items, $_) } | Select-Object -First 1 }
                    'DisplayName' { return @($Items | ForEach-Object { $_.ToString() }) | Where-Object { $_ -like 'Display name:*' } | ForEach-Object { [array]::IndexOf($Items, $_) } | Select-Object -First 1 }
                    'Rule' { return @($Items | ForEach-Object { $_.ToString() }) | Where-Object { $_ -like 'Role rule:*' } | ForEach-Object { [array]::IndexOf($Items, $_) } | Select-Object -First 1 }
                    default { return [array]::IndexOf($Items, 'Done') }
                }
            }
            return $null
        }
        $rolePromptCount = 0
        Mock Read-TextWithDefault {
            if ($Prompt -match 'CMR app key') { return 'renamed-contacts' }
            if ($Prompt -match 'Source app display name pattern') { return '^Contacts(?: \(Legacy\))?$' }
            if ($Prompt -match 'Actual platform role name') { $rolePromptCount++; return 'MicrosoftAppContributor' }
            if ($Prompt -match '^Principals') { return 'carol@example.com' }
            if ($Prompt -match 'Display name template') { return '' }
            return ''
        }

        $result = Invoke-SetupCmrEditor -Configuration $configuration -HelpDocRelativePath 'docs/usage/copilot-managed-runtime-apps.md' -HelpRef 'test'

        $result.Changed | Should -BeTrue
        $app = @($result.Configuration.Apps)[0]
        $app.key | Should -Be 'renamed-contacts'
        $app.sourceNamePattern | Should -Be '^Contacts(?: \(Legacy\))?$'
        $app.Contains('displayName') | Should -BeFalse
        @($app.roleAssignments)[0].role | Should -Be 'MicrosoftAppContributor'
        @(@($app.roleAssignments)[0].principals) | Should -Be @('carol@example.com')
    }

    It 'blocks Done while the CMR editor has validation errors' {
        $script:menuQueue = [System.Collections.Generic.Queue[object]]::new()
        $script:menuQueue.Enqueue(3)
        $script:menuQueue.Enqueue($null)
        Mock Select-FromMenu { $script:menuQueue.Dequeue() }
        $configuration = [pscustomobject]@{
            CmrCliVersion     = 'bad'
            CmrNodeVersion    = '24.24.0'
            Apps              = @()
        }
        $result = Invoke-SetupCmrEditor -Configuration $configuration -HelpDocRelativePath 'docs/usage/copilot-managed-runtime-apps.md' -HelpRef 'test'
        $result.Changed | Should -BeFalse
    }

    It 'edits an existing CMR app, adds a role rule and changes deployment mode' {
        $configuration = Get-SetupCmrConfiguration -Config @{
            cmrApps = @(@{
                    key               = 'contacts'
                    sourceNamePattern = '^Contacts$'
                    roleAssignments   = @(@{ role = 'MicrosoftAppReader'; principals = @('alice@example.com') })
                })
        }
        $mainQueue = [System.Collections.Generic.Queue[object]]::new()
        foreach ($choice in @(2, 4)) { $mainQueue.Enqueue($choice) }
        $appQueue = [System.Collections.Generic.Queue[object]]::new()
        foreach ($choice in @(2, 3, 'AddRule', 'Done')) { $appQueue.Enqueue($choice) }
        Mock Select-FromMenu {
            if ($Title -eq 'Copilot Managed Runtime apps') { return $mainQueue.Dequeue() }
            if ($Title -like "CMR app '*'") {
                $choice = $appQueue.Dequeue()
                if ($choice -eq 'AddRule') { return [array]::IndexOf($Items, 'Add role assignment rule') }
                if ($choice -eq 'Done') { return [array]::IndexOf($Items, 'Done') }
                return $choice
            }
            if ($Title -eq 'CMR deployment mode') { return 1 }
            return $null
        }
        Mock Read-TextWithDefault {
            if ($Prompt -match 'Display name template') { return 'Updated $(ALM_ENVIRONMENT_NAME)' }
            if ($Prompt -match 'Actual platform role name') { return 'RepositoryContributor' }
            if ($Prompt -match '^Principals') { return 'bob@example.com, $(CONTRIBUTORS)' }
            return ''
        }

        $result = Invoke-SetupCmrEditor -Configuration $configuration -HelpDocRelativePath 'docs/usage/copilot-managed-runtime-apps.md' -HelpRef 'test'

        $result.Changed | Should -BeTrue
        $app = @($result.Configuration.Apps)[0]
        $app.deploymentMode | Should -Be 'source'
        $app.displayName | Should -Be 'Updated $(ALM_ENVIRONMENT_NAME)'
        @($app.roleAssignments).Count | Should -Be 2
        @($app.roleAssignments)[1].role | Should -Be 'RepositoryContributor'
        @(@($app.roleAssignments)[1].principals) | Should -Be @('bob@example.com', '$(CONTRIBUTORS)')
    }

    It 'reads, validates and synchronizes per-environment CMR override configuration' {
        $configuration = Get-SetupCmrConfiguration -Config @{
            cmrApps = @(@{
                    key                        = 'contacts'
                    connectionReferenceOverrides = @{
                        'shared-ref' = @{
                            authenticationType = '$(CMR_AUTH_TYPE)'
                            allowedActions     = @('get')
                            dataSets           = @{
                                current = @{
                                    datasetName = '$(CMR_DATASET_NAME)'
                                    dataSources = @{ contact = @{ tableName = '$(CMR_TABLE)' } }
                                }
                            }
                        }
                    }
                    appSettings                = @{ showHeader = '$(CMR_SHOW_HEADER)' }
                    configurationFiles         = @(@{ path = 'public/settings.json'; buildPath = 'settings.json' })
                    custom                     = 'keep'
                })
        }
        $app = @($configuration.Apps)[0]
        $app.connectionReferenceOverrides['shared-ref'].dataSets.current.dataSources.contact.tableName | Should -Be '$(CMR_TABLE)'
        $app.appSettings.showHeader | Should -Be '$(CMR_SHOW_HEADER)'
        $app.configurationFiles[0].buildPath | Should -Be 'settings.json'
        @(Test-SetupCmrConfiguration -Configuration $configuration) | Should -BeNullOrEmpty

        $invalidConfiguration = [pscustomobject]@{
            RequiresDataverse = $true
            Apps              = @(
                [ordered]@{
                    key = 'contacts'
                    connectionReferenceOverrides = @{
                        'shared-ref' = @{
                            id                 = '/changed'
                            sharedConnectionId = 'changed'
                            dataSets           = @{ missing = @{ dataSources = @{ contact = @{ tableName = 'x' } } } }
                            allowedActions     = @()
                        }
                    }
                    appSettings = @{ handler = { 'not executed' } }
                    configurationFiles = @(
                        @{ path = '../outside.json'; buildPath = 'settings.json' }
                        @{ path = 'public/settings.json'; buildPath = 'settings.json' }
                        @{ path = 'public/settings.json'; buildPath = 'settings-2.json' }
                    )
                }
            )
        }
        $issues = @(Test-SetupCmrConfiguration -Configuration $invalidConfiguration)
        ($issues.Message -join "`n") | Should -Match "cannot override field 'id'"
        ($issues.Message -join "`n") | Should -Match "cannot override field 'sharedConnectionId'"
        ($issues.Message -join "`n") | Should -Match 'contain a scriptblock'
        ($issues.Message -join "`n") | Should -Match 'must not contain empty'
        ($issues.Message -join "`n") | Should -Match 'lists build output path ''settings.json'' more than once'
        ($issues.Message -join "`n") | Should -Match 'lists source path ''public/settings.json'' more than once'

        { Get-SetupCmrConfiguration -Config @{ cmrApps = @(@{ key = 'contacts'; connectionReferenceOverrides = 'bad' }) } } |
            Should -Throw '*connectionReferenceOverrides must be a hashtable*'
        { Get-SetupCmrConfiguration -Config @{ cmrApps = @(@{ key = 'contacts'; appSettings = 'bad' }) } } |
            Should -Throw '*appSettings must be a hashtable*'
        { Get-SetupCmrConfiguration -Config @{ cmrApps = @(@{ key = 'contacts'; configurationFiles = @{} }) } } |
            Should -Throw '*configurationFiles must be an array*'

        $data = ConvertTo-SetupCmrConfigurationData -Configuration $configuration
        $data.cmrApps[0].custom | Should -Be 'keep'
        $data.cmrApps[0].connectionReferenceOverrides['shared-ref'].dataSets.current.datasetName | Should -Be '$(CMR_DATASET_NAME)'
        $data.cmrApps[0].appSettings.showHeader | Should -Be '$(CMR_SHOW_HEADER)'
        $data.cmrApps[0].configurationFiles[0].path | Should -Be 'public/settings.json'
    }

    It 'derives CMR runtime requirements from overrides, app settings and configuration files' {
        $repoRoot = Join-Path $TestDrive 'cmr-override-prereq-repo'
        $sourcePath = Join-Path $repoRoot (Join-Path 'cmr-apps' 'contacts')
        New-Item -ItemType Directory -Path (Join-Path $sourcePath 'public') -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $sourcePath 'public/settings.json') -Value '{"table":"$(CMR_TABLE)","api":"$(CMR_API | default: ''none'')"}'
        $configuration = Get-SetupCmrConfiguration -Config @{
            requiresDataverse = $false
            cmrApps           = @(@{
                    key                        = 'contacts'
                    connectionReferenceOverrides = @{
                        'shared-ref' = @{ dataSets = @{ current = @{ dataSources = @{ contact = @{ tableName = '$(CMR_TABLE)' } } } } }
                    }
                    appSettings                = @{ showHeader = '$(CMR_SHOW_HEADER)' }
                    configurationFiles         = @(@{ path = 'public/settings.json'; buildPath = 'settings.json' })
                })
        }
        $requirements = @(Get-SetupCmrRuntimeValueRequirement -Configuration $configuration -RepositoryRoot $repoRoot)
        $requirements.RuntimeName | Should -Contain 'CMR_TABLE'
        $requirements.RuntimeName | Should -Contain 'CMR_SHOW_HEADER'
        $requirements.RuntimeName | Should -Contain 'CMR_API'
        ($requirements | Where-Object RuntimeName -eq 'CMR_SHOW_HEADER').DisplayName | Should -Match 'App setting placeholder'
        ($requirements | Where-Object RuntimeName -eq 'CMR_API').DisplayName | Should -Match "Configuration file placeholder in 'public/settings\.json'"
        $missingRoot = Join-Path $TestDrive 'cmr-override-missing-repo'
        New-Item -ItemType Directory -Path (Join-Path $missingRoot (Join-Path 'cmr-apps' 'contacts')) -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $missingRoot (Join-Path 'cmr-apps/contacts' 'ms.config.json')) -Value @{ appId = [guid]::NewGuid().ToString(); connectionReferences = @{} } | ConvertTo-Json
        Get-SetupCmrConfigurationWarning -Configuration $configuration -RepositoryRoot $missingRoot | Should -Match "lists configuration file 'public/settings\.json', but cmr-apps/contacts/public/settings\.json does not exist"
    }

    It 'edits connection reference metadata overrides in the app editor' {
        $app = [ordered]@{
            key = 'contacts'
            connectionReferenceOverrides = [ordered]@{
                'shared-ref' = [ordered]@{
                    dataSets = [ordered]@{
                        current = [ordered]@{
                            dataSources = [ordered]@{ contact = [ordered]@{ tableName = 'contacts' } }
                        }
                    }
                }
            }
        }
        $script:cmrMenuQueue = [System.Collections.Generic.Queue[string]]::new()
        foreach ($choice in @(
                'Connection reference override: shared-ref'
                'Authentication type override:'
                'Data set overrides:'
                'Dataset override: current'
                'Target dataset name:'
                'Data source overrides:'
                'Metadata override: contact.tableName'
                'Done'
                'Done'
                'Done'
                'Done'
                'Done'
            )) { $script:cmrMenuQueue.Enqueue($choice) }
        Mock Select-FromMenu {
            $choice = $script:cmrMenuQueue.Dequeue()
            $match = @($Items | Where-Object { ([string]$_).StartsWith($choice, [System.StringComparison]::OrdinalIgnoreCase) } | Select-Object -First 1)
            if ($match.Count -eq 0) { throw "Menu item '$choice' was not found in '$Title'." }
            return [array]::IndexOf($Items, $match[0])
        }
        Mock Read-TextWithDefault {
            if ($Prompt -match 'Authentication type override') { return 'ServicePrincipalOauth' }
            if ($Prompt -match 'Target dataset name') { return 'target-current' }
            if ($Prompt -match "Value for data source 'contact' field 'tableName'") { return "'`$(CMR_TABLE)'" }
            throw "Unexpected prompt: $Prompt"
        }
        Invoke-SetupCmrConnectionReferenceOverridesEditor -App $app -AppKey 'contacts' -HelpDocRelativePath 'docs/usage/copilot-managed-runtime-apps.md' -HelpRef 'test'
        $override = $app.connectionReferenceOverrides['shared-ref']
        $override.authenticationType | Should -Be 'ServicePrincipalOauth'
        $override.dataSets.current.datasetName | Should -Be 'target-current'
        $override.dataSets.current.dataSources.contact.tableName | Should -Be '$(CMR_TABLE)'
    }

    It 'edits app settings overrides and configuration files in the app editor' {
        $app = [ordered]@{ key = 'contacts' }
        $script:cmrMenuQueue = [System.Collections.Generic.Queue[string]]::new()
        foreach ($choice in @('Add app setting override', 'Done')) { $script:cmrMenuQueue.Enqueue($choice) }
        Mock Select-FromMenu {
            $choice = $script:cmrMenuQueue.Dequeue()
            $match = @($Items | Where-Object { ([string]$_).StartsWith($choice, [System.StringComparison]::OrdinalIgnoreCase) } | Select-Object -First 1)
            if ($match.Count -eq 0) { throw "Menu item '$choice' was not found in '$Title'." }
            return [array]::IndexOf($Items, $match[0])
        }
        Mock Read-TextWithDefault {
            if ($Prompt -match 'CMR app setting name') { return 'showHeader' }
            if ($Prompt -match "Value for CMR app setting 'showHeader'") { return '$false' }
            throw "Unexpected prompt: $Prompt"
        }
        Invoke-SetupCmrAppSettingsEditor -App $app -AppKey 'contacts' -HelpDocRelativePath 'docs/usage/copilot-managed-runtime-apps.md' -HelpRef 'test'
        $app.appSettings.showHeader | Should -BeFalse

        $script:cmrMenuResponses = [System.Collections.Generic.Queue[object]]::new()
        $script:cmrMenuResponses.Enqueue(@{ Pattern = '^CMR app .* configuration files$'; Choice = 'Add configuration file' })
        $script:cmrMenuResponses.Enqueue(@{ Pattern = '^CMR app .* configuration files$'; Choice = 'Done' })
        Mock Select-FromMenu {
            $response = $script:cmrMenuResponses.Dequeue()
            $choice = [string]$response.Choice
            $match = @($Items | Where-Object { ([string]$_).StartsWith($choice, [System.StringComparison]::OrdinalIgnoreCase) } | Select-Object -First 1)
            if ($match.Count -eq 0) { throw "Menu item '$choice' was not found in '$Title'." }
            return [array]::IndexOf($Items, $match[0])
        }
        Mock Read-TextWithDefault {
            if ($Prompt -match 'Configuration file source path') { return 'public/settings.json' }
            if ($Prompt -match 'Build output path') { return 'settings.json' }
            throw "Unexpected prompt: $Prompt"
        }
        Invoke-SetupCmrConfigurationFilesEditor -App $app -AppKey 'contacts' -HelpDocRelativePath 'docs/usage/copilot-managed-runtime-apps.md' -HelpRef 'test'
        @($app.configurationFiles).Count | Should -Be 1
        $app.configurationFiles[0].path | Should -Be 'public/settings.json'
        $app.configurationFiles[0].buildPath | Should -Be 'settings.json'
    }

    It 'exposes override editors as rows in the CMR app form' {
        $configuration = Get-SetupCmrConfiguration -Config @{
            cmrApps = @(@{
                    key                        = 'contacts'
                    connectionReferenceOverrides = @{ 'shared-ref' = @{ authenticationType = 'Oauth' } }
                    appSettings                = @{ showHeader = $true }
                    configurationFiles         = @('public/settings.json')
                })
        }
        $script:cmrMainMenuCalls = 0
        $script:cmrAppForm = $null
        Mock Select-FromMenu {
            if ($Title -eq 'Copilot Managed Runtime apps') {
                $script:cmrMainMenuCalls++
                if ($script:cmrMainMenuCalls -eq 1) {
                    $match = @($Items | Where-Object { ([string]$_).StartsWith('CMR app: contacts') } | Select-Object -First 1)
                    return [array]::IndexOf($Items, $match[0])
                }
                return [array]::IndexOf($Items, 'Done')
            }
            if ($Title -like "CMR app '*'") {
                $script:cmrAppForm = $MenuSections[0]
                return [array]::IndexOf($Items, 'Done')
            }
            throw "Unexpected menu '$Title'."
        }
        Invoke-SetupCmrEditor -Configuration $configuration -HelpDocRelativePath 'docs/usage/copilot-managed-runtime-apps.md' -HelpRef 'test' | Out-Null
        $labels = @($script:cmrAppForm.Rows | ForEach-Object { $_.Cells[0] })
        $values = @($script:cmrAppForm.Rows | ForEach-Object { $_.Cells[1] })
        $labels | Should -Contain 'Connection reference overrides'
        $labels | Should -Contain 'App settings overrides'
        $labels | Should -Contain 'Configuration files'
        ($values[$labels.IndexOf('Connection reference overrides')]) | Should -Be '1 connection reference(s)'
        ($values[$labels.IndexOf('App settings overrides')]) | Should -Be '1 app setting(s)'
        ($values[$labels.IndexOf('Configuration files')]) | Should -Be '1 file(s)'
    }
}

Describe 'Playwright UI test setup values' {
    It 'adds selected account values and the environment URL to the provider write set' {
        $environment = [pscustomobject]@{
            ShortName              = 'TEST'
            Url                    = 'https://contoso-test.crm.dynamics.com'
            DataverseRuntimeValues = @{
                ALM_TEST_MAKER_USERNAME    = [pscustomobject]@{ Value = 'maker@contoso.com'; IsConfigured = $true; IsSensitive = $false }
                ALM_TEST_MAKER_PASSWORD    = [pscustomobject]@{ Value = 'password-value'; IsConfigured = $true; IsSensitive = $true }
                ALM_TEST_MAKER_TOTP_SECRET = [pscustomobject]@{ Value = 'JBSWY3DPEHPK3PXP'; IsConfigured = $true; IsSensitive = $true }
            }
        }

        $writeSet = Get-SetupDataverseRuntimeValueWriteSet -EnvironmentConfiguration $environment -PlaywrightAccounts @('maker')

        $writeSet.Variables['ALM_TEST_MAKER_USERNAME'] | Should -Be 'maker@contoso.com'
        $writeSet.Variables['DATAVERSE_URL'] | Should -Be 'https://contoso-test.crm.dynamics.com'
        $writeSet.SecretVariables['ALM_TEST_MAKER_PASSWORD'] | Should -Be 'password-value'
        $writeSet.SecretVariables['ALM_TEST_MAKER_TOTP_SECRET'] | Should -Be 'JBSWY3DPEHPK3PXP'
        $writeSet.VariablesToDelete | Should -Not -Contain 'ALM_TEST_MAKER_USERNAME'
        $writeSet.SecretsToDelete | Should -Not -Contain 'ALM_TEST_MAKER_PASSWORD'
    }

    It 'does not erase missing test account secrets during an unrelated apply' {
        $environment = [pscustomobject]@{
            ShortName              = 'TEST'
            Url                    = 'https://contoso-test.crm.dynamics.com'
            DataverseRuntimeValues = @{}
        }

        $writeSet = Get-SetupDataverseRuntimeValueWriteSet -EnvironmentConfiguration $environment -PlaywrightAccounts @('maker')

        $writeSet.SecretsToDelete | Should -Not -Contain 'ALM_TEST_MAKER_PASSWORD'
        $writeSet.VariablesToDelete | Should -Not -Contain 'ALM_TEST_MAKER_USERNAME'
    }

    It 'writes certificate values and removes password credentials when certificate authentication is selected' {
        $environment = [pscustomobject]@{
            ShortName              = 'TEST'
            Url                    = 'https://contoso-test.crm.dynamics.com'
            DataverseRuntimeValues = @{
                ALM_TEST_MAKER_USERNAME             = [pscustomobject]@{ Value = 'maker@contoso.com'; IsConfigured = $true; IsSensitive = $false }
                ALM_TEST_MAKER_PASSWORD             = [pscustomobject]@{ Value = 'password-value'; IsConfigured = $true; IsSensitive = $true }
                ALM_TEST_MAKER_TOTP_SECRET          = [pscustomobject]@{ Value = 'JBSWY3DPEHPK3PXP'; IsConfigured = $true; IsSensitive = $true }
                ALM_TEST_MAKER_CERTIFICATE          = [pscustomobject]@{ Value = 'YmFzZTY0LXBmeA=='; IsConfigured = $true; IsSensitive = $true }
                ALM_TEST_MAKER_CERTIFICATE_PASSWORD = [pscustomobject]@{ Value = 'pfx-password-value'; IsConfigured = $true; IsSensitive = $true }
            }
        }

        $writeSet = Get-SetupDataverseRuntimeValueWriteSet -EnvironmentConfiguration $environment -PlaywrightAccounts @('maker') -PlaywrightAuthentication Certificate

        $writeSet.SecretVariables['ALM_TEST_MAKER_CERTIFICATE'] | Should -Be 'YmFzZTY0LXBmeA=='
        $writeSet.SecretVariables['ALM_TEST_MAKER_CERTIFICATE_PASSWORD'] | Should -Be 'pfx-password-value'
        $writeSet.SecretsToDelete | Should -Contain 'ALM_TEST_MAKER_PASSWORD'
        $writeSet.SecretsToDelete | Should -Contain 'ALM_TEST_MAKER_TOTP_SECRET'
        $writeSet.SecretsToDelete | Should -Not -Contain 'ALM_TEST_MAKER_CERTIFICATE'
    }

    It 'removes certificate credentials when password authentication is selected' {
        $environment = [pscustomobject]@{
            ShortName              = 'TEST'
            Url                    = 'https://contoso-test.crm.dynamics.com'
            DataverseRuntimeValues = @{
                ALM_TEST_MAKER_USERNAME             = [pscustomobject]@{ Value = 'maker@contoso.com'; IsConfigured = $true; IsSensitive = $false }
                ALM_TEST_MAKER_CERTIFICATE          = [pscustomobject]@{ Value = 'YmFzZTY0LXBmeA=='; IsConfigured = $true; IsSensitive = $true }
                ALM_TEST_MAKER_CERTIFICATE_PASSWORD = [pscustomobject]@{ Value = 'pfx-password-value'; IsConfigured = $true; IsSensitive = $true }
            }
        }

        $writeSet = Get-SetupDataverseRuntimeValueWriteSet -EnvironmentConfiguration $environment -PlaywrightAccounts @('maker') -PlaywrightAuthentication Password

        $writeSet.SecretsToDelete | Should -Contain 'ALM_TEST_MAKER_CERTIFICATE'
        $writeSet.SecretsToDelete | Should -Contain 'ALM_TEST_MAKER_CERTIFICATE_PASSWORD'
        $writeSet.SecretVariables.Keys | Should -Not -Contain 'ALM_TEST_MAKER_CERTIFICATE'
    }

    It 'ignores null or blank Playwright account slots' {
        $writeSet = Get-SetupDataverseRuntimeValueWriteSet `
            -EnvironmentConfiguration ([pscustomobject]@{ Url = 'https://dev.example.com'; DataverseRuntimeValues = @{} }) `
            -PlaywrightAccounts @($null, '')

        $writeSet.Variables.Keys | Should -Not -Contain 'DATAVERSE_URL'
        @($writeSet.Variables.Keys).Count | Should -Be 0
        @($writeSet.SecretVariables.Keys).Count | Should -Be 0
    }
}

Describe 'Bounded setup identifiers' {
    It 'returns short values with their disambiguator unchanged' {
        Get-BoundedSetupIdentifier -Value 'main_TEST' -MaxLength 56 | Should -Be 'main_TEST'
        Get-BoundedSetupIdentifier -Value 'main_TEST' -MaxLength 56 -Disambiguator '_2' | Should -Be 'main_TEST_2'
    }

    It 'truncates long values with a deterministic hash suffix within the limit' {
        $value = 'a' * 80
        $first = Get-BoundedSetupIdentifier -Value $value -MaxLength 56 -HashSource 'branch|env' -Separator '_'
        $second = Get-BoundedSetupIdentifier -Value $value -MaxLength 56 -HashSource 'branch|env' -Separator '_'
        $first | Should -Be $second
        $first.Length | Should -Be 56
        $first | Should -Match '^a+_[0-9a-f]{8}$'

        $different = Get-BoundedSetupIdentifier -Value $value -MaxLength 56 -HashSource 'branch|other' -Disambiguator '_2' -Separator '_'
        $different | Should -Not -Be $first
        $different.Length | Should -Be 56
    }

    It 'uses the requested separator for artifact-style identifiers' {
        $name = Get-BoundedSetupIdentifier -Value ('environment-analysis-' + ('a' * 300)) -MaxLength 256 -HashSource 'long|env' -Separator '-'
        $name.Length | Should -Be 256
        $name | Should -Match '-[0-9a-f]{8}$'
    }
}

Describe 'Unmanaged cleanup solution settings' {
    It 'reports the configured cleanup mode in the advanced settings summary and menu' {
        $previousProfile = Get-Variable -Name SetupVersionProfile -Scope Script -ErrorAction SilentlyContinue
        try {
            $script:SetupVersionProfile = Resolve-AlmVersionProfile -Ref 'main'
            Get-SetupSolutionAdvancedSettingsSummary -Entry @{ unmanagedCleanup = 'Delete' } -Compact |
                Should -Match 'cleanup: Delete'
            Get-SetupSolutionAdvancedSettingsSummary -Entry @{ unmanagedCleanup = 'Delete' } |
                Should -Match 'unmanaged cleanup: Delete'
            @(Get-SetupSolutionAdvancedSettingsMenuItems -Entry @{ unmanagedCleanup = 'Delete' }) |
                Should -Contain 'Unmanaged cleanup: Delete'
            (Test-AlmSetupFeatureConfigured -Capability 'unmanaged-cleanup' -Configuration @{ solutions = @(@{ name = 'Example'; unmanagedCleanup = 'Delete' }) }) | Should -BeTrue
            (Test-AlmVersionProfileCapability -ProfileId 'v1.37.1' -Capability 'unmanaged-cleanup') | Should -BeFalse
            (Get-AlmConfigKeyCapability -Key 'solutions.unmanagedCleanup') | Should -Be 'unmanaged-cleanup'
        }
        finally {
            if ($null -ne $previousProfile) {
                Set-Variable -Name SetupVersionProfile -Scope Script -Value $previousProfile.Value
            }
            else {
                Remove-Variable -Name SetupVersionProfile -Scope Script -ErrorAction SilentlyContinue
            }
        }
    }

    It 'writes unmanagedCleanup and rejects invalid values' {
        $configPath = Join-Path $TestDrive 'cleanup-config.psd1'
        Set-Content -LiteralPath $configPath -Value "@{ solutions = @() }"
        Set-AlmConfigSolutionsInFile -ConfigPath $configPath -Solutions @(
            @{ name = 'Example'; unmanagedCleanup = 'Delete' }
        ) -Confirm:$false | Should -BeTrue
        $content = Get-Content -LiteralPath $configPath -Raw
        $content | Should -Match "unmanagedCleanup = 'Delete'"
        { Set-AlmConfigSolutionsInFile -ConfigPath $configPath -Solutions @(
                @{ name = 'Example'; unmanagedCleanup = 'Bogus' }
            ) -Confirm:$false } | Should -Throw '*unmanagedCleanup*'
        Set-AlmConfigSolutionsInFile -ConfigPath $configPath -Solutions @(
            @{ name = 'Example'; unmanagedCleanup = $null }
        ) -Confirm:$false | Should -BeTrue
        (Get-Content -LiteralPath $configPath -Raw) | Should -Not -Match 'unmanagedCleanup'
    }

    It 'reports nested solutions.unmanagedCleanup as unsupported for older version profiles' {
        $oldConfig = @{ solutions = @(@{ name = 'Example'; unmanagedCleanup = 'Delete' }) }
        $unsupported = @(Get-AlmUnsupportedConfigKey -Config $oldConfig -VersionProfile (Resolve-AlmVersionProfile -Ref 'v1.37.1'))
        @($unsupported | Where-Object { $_.Key -eq 'solutions.unmanagedCleanup' }).Count | Should -Be 1
        @(Get-AlmUnsupportedConfigKey -Config $oldConfig -VersionProfile (Resolve-AlmVersionProfile -Ref 'current')).Count | Should -Be 0
    }
}

Describe 'BUILD validation environment map normalization' {
    It 'normalizes a refs/heads branch key to the plain branch name' {
        $map = Get-AlmSetupBuildValidationEnvironmentMap -BranchStates @(
            [pscustomobject]@{
                BranchName                     = 'refs/heads/main'
                BuildValidationEnabled         = $true
                BuildValidationEnvironmentName = 'Build-main'
            }
        )

        @($map.Keys) | Should -Be @('main')
        $map['main'] | Should -Be 'Build-main'
    }

    It 'keeps ordinary branch punctuation that the shared template can escape' {
        $map = Get-AlmSetupBuildValidationEnvironmentMap -BranchStates @(
            [pscustomobject]@{
                BranchName                     = "feature/release-it's_1"
                BuildValidationEnabled         = $true
                BuildValidationEnvironmentName = 'Build-feature'
            }
        )

        @($map.Keys) | Should -Be @("feature/release-it's_1")
    }

    It 'rejects a tag key because the map selects branches' {
        { Get-AlmSetupBuildValidationEnvironmentMap -BranchStates @(
                [pscustomobject]@{
                    BranchName                     = 'refs/tags/v1.2.3'
                    BuildValidationEnabled         = $true
                    BuildValidationEnvironmentName = 'Build-tag'
                }
            ) } | Should -Throw "*'refs/tags/v1.2.3' because it is a tag*"
    }

    It 'rejects a branch name that cannot become a CI job identifier' {
        # Non-ASCII branch names survive Git but cannot be escaped into a valid
        # job identifier, which would break compilation for every branch.
        $nonAsciiCharacter = [char]0x00FC
        $nonAsciiBranch = "feature/$($nonAsciiCharacter)ber"
        { Get-AlmSetupBuildValidationEnvironmentMap -BranchStates @(
                [pscustomobject]@{
                    BranchName                     = $nonAsciiBranch
                    BuildValidationEnabled         = $true
                    BuildValidationEnvironmentName = 'Build-uber'
                }
            ) } | Should -Throw "*$nonAsciiBranch*'$nonAsciiCharacter'*CI job name*"
        { Get-AlmSetupBuildValidationEnvironmentMap -BranchStates @(
                [pscustomobject]@{
                    BranchName                     = 'feature/new feature'
                    BuildValidationEnabled         = $true
                    BuildValidationEnvironmentName = 'Build-space'
                }
            ) } | Should -Throw "*feature/new feature*CI job name*"
    }

    It 'rejects duplicate keys that normalize to the same branch' {
        { Get-AlmSetupBuildValidationEnvironmentMap -BranchStates @(
                [pscustomobject]@{
                    BranchName                     = 'refs/heads/main'
                    BuildValidationEnabled         = $true
                    BuildValidationEnvironmentName = 'Build-one'
                }
                [pscustomobject]@{
                    BranchName                     = 'MAIN'
                    BuildValidationEnabled         = $true
                    BuildValidationEnvironmentName = 'Build-two'
                }
            ) } | Should -Throw "*'MAIN' more than once*"
    }
}
