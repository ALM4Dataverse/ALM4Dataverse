# Keep the endpoint mapping in sync with pipelines/scripts/cloud-configuration.ps1.
# Setup installers embed only setup files, while pipeline artifacts embed only the
# pipeline scripts, so both copies are required at runtime.

$script:SetupCloudConfiguration = $null

function Get-AlmCloudNames {
    <#
    .SYNOPSIS
        Returns the cloud names accepted by the cloud setting.
    .DESCRIPTION
        Names are the canonical values stored in alm-config.psd1 and passed to the
        CMR CLI. Aliases are intentionally not accepted so configuration errors are
        visible instead of silently changing the target service.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Returns the supported cloud names as one collection.')]
    [OutputType([string[]])]
    param()

    return @('public', 'test', 'preprod', 'usgov', 'usgovhigh', 'usgovdod', 'china')
}

function Resolve-AlmCloudName {
    <#
    .SYNOPSIS
        Normalizes and validates one cloud name.
    .PARAMETER Cloud
        Configured cloud name. Null or empty selects public.
    #>
    [OutputType([string])]
    param(
        [Parameter()][AllowNull()][AllowEmptyString()][string]$Cloud
    )

    if ([string]::IsNullOrWhiteSpace($Cloud)) {
        return 'public'
    }
    $normalized = $Cloud.Trim().ToLowerInvariant()
    $supported = Get-AlmCloudNames
    if ($normalized -notin $supported) {
        throw "cloud '$Cloud' is invalid. Use one of: $($supported -join ', ')."
    }
    return $normalized
}

function Get-AlmCloudConfiguration {
    <#
    .SYNOPSIS
        Returns the service endpoints and authentication settings for one cloud.
    .DESCRIPTION
        Maps the ALM4Dataverse cloud name to the Power Platform API, Power Platform
        admin API, Dataverse discovery, Microsoft Entra authority, Azure CLI and PAC
        endpoints. The values are intentionally data-only so callers can test and
        override them without network access.
    .PARAMETER Cloud
        Cloud name from alm-config.psd1. Null or empty selects public.
    .OUTPUTS
        PSCustomObject with Name, PowerPlatformApiUrl, EnvironmentApiHost, BapApiUrl,
        DiscoveryServiceUrl, AuthorityHost, AuthorityHostWithSlash, GraphApiUrl,
        GraphApiBaseUrl, AzureEnvironment, PacCloud and PowerAppsServiceResource.
    #>
    [OutputType([pscustomobject])]
    param(
        [Parameter()][AllowNull()][AllowEmptyString()][string]$Cloud
    )

    $name = Resolve-AlmCloudName -Cloud $Cloud
    switch ($name) {
        'public' {
            $values = @{
                PowerPlatformApiUrl = 'https://api.powerplatform.com'
                BapApiUrl = 'https://api.bap.microsoft.com'
                DiscoveryServiceUrl = 'https://globaldisco.crm.dynamics.com'
                AuthorityHost = 'https://login.microsoftonline.com'
                GraphApiUrl = 'https://graph.microsoft.com'
                AzureEnvironment = 'AzureCloud'
                KeyVaultDnsSuffix = 'vault.azure.net'
                PacCloud = 'Public'
                PowerAppsServiceResource = 'https://service.powerapps.com/'
            }
        }
        'test' {
            $values = @{
                PowerPlatformApiUrl = 'https://api.test.powerplatform.com'
                BapApiUrl = 'https://test.api.bap.microsoft.com'
                DiscoveryServiceUrl = 'https://globaldisco.crm.dynamics.com'
                AuthorityHost = 'https://login.microsoftonline.com'
                GraphApiUrl = 'https://graph.microsoft.com'
                AzureEnvironment = 'AzureCloud'
                KeyVaultDnsSuffix = 'vault.azure.net'
                PacCloud = 'Public'
                PowerAppsServiceResource = 'https://service.powerapps.com/'
            }
        }
        'preprod' {
            $values = @{
                PowerPlatformApiUrl = 'https://api.preprod.powerplatform.com'
                BapApiUrl = 'https://preprod.api.bap.microsoft.com'
                DiscoveryServiceUrl = 'https://globaldisco.crm.dynamics.com'
                AuthorityHost = 'https://login.microsoftonline.com'
                GraphApiUrl = 'https://graph.microsoft.com'
                AzureEnvironment = 'AzureCloud'
                KeyVaultDnsSuffix = 'vault.azure.net'
                PacCloud = 'Public'
                PowerAppsServiceResource = 'https://service.powerapps.com/'
            }
        }
        'usgov' {
            $values = @{
                PowerPlatformApiUrl = 'https://api.gov.powerplatform.microsoft.us'
                BapApiUrl = 'https://gov.api.bap.microsoft.us'
                DiscoveryServiceUrl = 'https://globaldisco.crm9.dynamics.com'
                AuthorityHost = 'https://login.microsoftonline.us'
                GraphApiUrl = 'https://graph.microsoft.us'
                AzureEnvironment = 'AzureUSGovernment'
                KeyVaultDnsSuffix = 'vault.usgovcloudapi.net'
                PacCloud = 'UsGov'
                PowerAppsServiceResource = 'https://service.powerapps.us/'
            }
        }
        'usgovhigh' {
            $values = @{
                PowerPlatformApiUrl = 'https://api.high.powerplatform.microsoft.us'
                BapApiUrl = 'https://high.api.bap.microsoft.us'
                DiscoveryServiceUrl = 'https://globaldisco.crm.microsoftdynamics.us'
                AuthorityHost = 'https://login.microsoftonline.us'
                GraphApiUrl = 'https://graph.microsoft.us'
                AzureEnvironment = 'AzureUSGovernment'
                KeyVaultDnsSuffix = 'vault.usgovcloudapi.net'
                PacCloud = 'UsGovHigh'
                PowerAppsServiceResource = 'https://service.powerapps.us/'
            }
        }
        'usgovdod' {
            $values = @{
                PowerPlatformApiUrl = 'https://api.appsplatform.us'
                BapApiUrl = 'https://api.bap.appsplatform.us'
                DiscoveryServiceUrl = 'https://globaldisco.crm.appsplatform.us'
                AuthorityHost = 'https://login.microsoftonline.us'
                GraphApiUrl = 'https://graph.microsoft.us'
                AzureEnvironment = 'AzureUSGovernment'
                KeyVaultDnsSuffix = 'vault.usgovcloudapi.net'
                PacCloud = 'UsGovDod'
                PowerAppsServiceResource = 'https://service.powerapps.us/'
            }
        }
        'china' {
            $values = @{
                PowerPlatformApiUrl = 'https://api.powerplatform.partner.microsoftonline.cn'
                BapApiUrl = 'https://api.bap.partner.microsoftonline.cn'
                DiscoveryServiceUrl = 'https://globaldisco.crm.dynamics.cn'
                AuthorityHost = 'https://login.chinacloudapi.cn'
                GraphApiUrl = 'https://microsoftgraph.chinacloudapi.cn'
                AzureEnvironment = 'AzureChinaCloud'
                KeyVaultDnsSuffix = 'vault.azure.cn'
                PacCloud = 'China'
                PowerAppsServiceResource = 'https://service.powerapps.cn/'
            }
        }
    }

    $fabricApiUrl = if ($name -eq 'public') { 'https://api.fabric.microsoft.com' } else { '' }
    return [pscustomobject]@{
        Name                     = $name
        PowerPlatformApiUrl      = $values.PowerPlatformApiUrl
        PowerPlatformApiScope    = "$($values.PowerPlatformApiUrl)/.default"
        EnvironmentApiHost       = "environment.$(([uri]$values.PowerPlatformApiUrl).Host)"
        BapApiUrl                = $values.BapApiUrl
        BapApiScope              = "$($values.BapApiUrl)/.default"
        DiscoveryServiceUrl      = $values.DiscoveryServiceUrl
        AuthorityHost            = $values.AuthorityHost
        AuthorityHostWithSlash   = "$($values.AuthorityHost)/"
        GraphApiUrl              = $values.GraphApiUrl
        GraphApiBaseUrl          = "$($values.GraphApiUrl)/v1.0"
        AzureEnvironment         = $values.AzureEnvironment
        KeyVaultDnsSuffix        = $values.KeyVaultDnsSuffix
        PacCloud                 = $values.PacCloud
        PowerAppsServiceResource = $values.PowerAppsServiceResource
        FabricApiUrl             = $fabricApiUrl
        FabricApiScope           = if ($fabricApiUrl) { "$fabricApiUrl/.default" } else { '' }
    }
}

function Get-AlmConfiguredCloud {
    <#
    .SYNOPSIS
        Reads the cloud setting from a merged ALM configuration.
    .PARAMETER Config
        Merged alm-config.psd1 hashtable. A missing cloud selects public.
    #>
    [OutputType([pscustomobject])]
    param(
        [Parameter()][AllowNull()][System.Collections.IDictionary]$Config
    )

    $cloud = if ($null -ne $Config -and $Config.Contains('cloud')) { [string]$Config['cloud'] } else { 'public' }
    return Get-AlmCloudConfiguration -Cloud $cloud
}

function Get-SetupCloudConfiguration {
    <#
    .SYNOPSIS
        Returns the cloud used by setup's Power Platform and Dataverse calls.
    .DESCRIPTION
        Prefers a value already set by the setup flow, then the application
        alm-config.psd1 under the supplied or current path, then the ALM_CLOUD
        environment variable, then public. Guided setup edits the value through
        Invoke-SetupCloudConfigurationEditor; non-interactive runs start on public
        unless the committed configuration or ALM_CLOUD selects another cloud.
    .PARAMETER ConfigPath
        Optional alm-config.psd1 path to read before probing the current directory.
    #>
    [OutputType([pscustomobject])]
    param(
        [Parameter()][string]$ConfigPath
    )

    if ($null -ne $script:SetupCloudConfiguration) {
        return $script:SetupCloudConfiguration
    }

    $cloudName = [Environment]::GetEnvironmentVariable('ALM_CLOUD')
    $candidatePath = if (-not [string]::IsNullOrWhiteSpace($ConfigPath)) {
        $ConfigPath
    }
    else {
        Join-Path (Get-Location).Path 'alm-config.psd1'
    }
    if (Test-Path -LiteralPath $candidatePath -PathType Leaf) {
        try {
            $config = if ($null -ne (Get-Command Get-AlmConfigForSetup -ErrorAction SilentlyContinue)) {
                Get-AlmConfigForSetup -ConfigPath $candidatePath
            }
            else {
                Import-PowerShellDataFile -LiteralPath $candidatePath
            }
            if ($null -ne $config -and $config.Contains('cloud')) {
                $cloudName = [string]$config['cloud']
            }
        }
        catch {
            Write-Verbose "Could not read cloud from '$candidatePath': $($_.Exception.Message)"
        }
    }

    $script:SetupCloudConfiguration = Get-AlmCloudConfiguration -Cloud $cloudName
    return $script:SetupCloudConfiguration
}

function Initialize-SetupCloudConfiguration {
    <#
    .SYNOPSIS
        Sets the cached setup cloud from the merged application configuration.
    .PARAMETER Config
        Merged alm-config.psd1 hashtable.
    #>
    [OutputType([pscustomobject])]
    param(
        [Parameter()][AllowNull()][System.Collections.IDictionary]$Config
    )

    $script:SetupCloudConfiguration = Get-AlmConfiguredCloud -Config $Config
    return $script:SetupCloudConfiguration
}

function Set-SetupCloudConfigurationSetting {
    <#
    .SYNOPSIS
        Stores a changed setup cloud in a configuration settings map.
    .DESCRIPTION
        The settings writer preserves root keys that are not supplied, so the cloud
        is written only when the current setup selection differs from the committed
        value. That keeps an unchanged one-line `cloud` entry and its comment intact.
        Returns whether the map changed.
    .PARAMETER Settings
        Root setup settings map passed to the artifact generator.
    .PARAMETER CommittedCloudName
        Cloud value from the existing alm-config.psd1, or public when it has none.
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory)][System.Collections.IDictionary]$Settings,
        [Parameter(Mandatory)][string]$CommittedCloudName
    )

    if (-not $PSCmdlet.ShouldProcess('setup cloud setting', 'Update cloud configuration setting')) {
        return $false
    }

    $currentCloudName = (Get-SetupCloudConfiguration).Name
    $committedCloudName = Resolve-AlmCloudName -Cloud $CommittedCloudName
    if ($currentCloudName -ne $committedCloudName) {
        $Settings['cloud'] = $currentCloudName
        return $true
    }
    if ($Settings.Contains('cloud')) {
        $Settings.Remove('cloud')
    }
    return $false
}

function Get-SetupGraphApiUrl {
    <#
    .SYNOPSIS
        Returns the Microsoft Graph host for the configured cloud.
    .DESCRIPTION
        Entra identity provisioning uses Graph, whose host changes with the cloud.
        Callers append the API version path or use Get-SetupGraphApiBaseUrl.
    #>
    [OutputType([string])]
    param()

    return (Get-SetupCloudConfiguration).GraphApiUrl
}

function Get-SetupGraphApiBaseUrl {
    <#
    .SYNOPSIS
        Returns the versioned Microsoft Graph base URL for the configured cloud.
    #>
    [OutputType([string])]
    param()

    return (Get-SetupCloudConfiguration).GraphApiBaseUrl
}

function Get-SetupCloudDisplayName {
    <#
    .SYNOPSIS
        Returns the user-facing name for one cloud setting.
    .PARAMETER Name
        Canonical cloud name from Get-AlmCloudNames.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Returns one display label for a cloud name.')]
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][string]$Name
    )

    switch (Resolve-AlmCloudName -Cloud $Name) {
        'public' { return 'Public cloud' }
        'test' { return 'Microsoft 365 test cloud' }
        'preprod' { return 'Microsoft 365 pre-production cloud' }
        'usgov' { return 'US Government GCC' }
        'usgovhigh' { return 'US Government GCC High' }
        'usgovdod' { return 'US Government DoD' }
        'china' { return 'Microsoft Cloud for China' }
    }
}

function Get-SetupCloudConfigurationSummary {
    <#
    .SYNOPSIS
        Summarizes the cloud shown on the guided setup step.
    .PARAMETER Cloud
        Cloud configuration from Get-SetupCloudConfiguration or a cloud name.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Summarizes the single configured cloud.')]
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][AllowNull()][object]$Cloud
    )

    $name = if ($Cloud -is [string]) {
        Resolve-AlmCloudName -Cloud $Cloud
    }
    elseif ($null -ne $Cloud) {
        [string]$Cloud.Name
    }
    else {
        'public'
    }
    $label = Get-SetupCloudDisplayName -Name $name
    # The support note is deliberately visible in the menu so a non-public choice
    # is never presented as validated when only the public cloud has been tested.
    $suffix = if ($name -eq 'public') { '' } else { ' (not tested)' }
    return "$label ($name)$suffix"
}

function Invoke-SetupCloudConfigurationEditor {
    <#
    .SYNOPSIS
        Selects the cloud used by guided setup and caches it for later steps.
    .DESCRIPTION
        Presents the supported clouds and returns whether the choice changed.
        The selection applies immediately to subsequent Power Platform, Dataverse
        discovery, authentication and CMR calls in this setup run. Cached Dataverse
        discovery and Entra lookups are cleared on change so a later picker cannot
        reuse results listed from the previous cloud.
    .PARAMETER CurrentCloud
        Current cloud configuration or cloud name. Null starts from public.
    .PARAMETER HelpDocRelativePath
        Configuration reference opened from the prompt help.
    .PARAMETER HelpRef
        Ref used for prompt help links.
    .OUTPUTS
        PSCustomObject with Changed, Name and Configuration.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter()][AllowNull()][object]$CurrentCloud,
        [Parameter()][string]$HelpDocRelativePath,
        [Parameter()][string]$HelpRef
    )

    $current = if ($CurrentCloud -is [string]) {
        Get-AlmCloudConfiguration -Cloud $CurrentCloud
    }
    elseif ($null -ne $CurrentCloud) {
        $CurrentCloud
    }
    else {
        Get-SetupCloudConfiguration
    }

    $names = @(Get-AlmCloudNames)
    $items = @($names | ForEach-Object {
            $label = "$(Get-SetupCloudDisplayName -Name $_) ($_)"
            if ($_ -eq $current.Name) { "$label - current" } else { $label }
        })
    $itemHelp = @{}
    foreach ($name in $names) {
        $itemHelp["$(Get-SetupCloudDisplayName -Name $name) ($name)"] = switch ($name) {
            'public' { 'Commercial cloud; the default and the only cloud tested end to end.' }
            'test' { 'Microsoft 365 test cloud for partners; requires Microsoft allowlisting.' }
            'preprod' { 'Microsoft 365 pre-production cloud for partners.' }
            'usgov' { 'US Government Community Cloud (GCC).' }
            'usgovhigh' { 'US Government GCC High.' }
            'usgovdod' { 'US Government Department of Defense.' }
            'china' { 'Microsoft Cloud for China operated by 21Vianet.' }
        }
        if ($name -eq $current.Name) {
            $itemHelp["$(Get-SetupCloudDisplayName -Name $name) ($name) - current"] = $itemHelp["$(Get-SetupCloudDisplayName -Name $name) ($name)"]
        }
    }

    $selection = Select-FromMenu `
        -Title 'Select the cloud for Power Platform and Dataverse' `
        -Items $items `
        -ItemHelp $itemHelp `
        -PromptGuidanceLines @(
            'Setup uses this cloud for sign-in, Power Platform, Dataverse discovery and CMR calls.',
            'Only the public cloud has been tested end to end. Report problems at https://github.com/ALM4Dataverse/ALM4Dataverse/issues.',
            'The value is written to alm-config.psd1 when you apply changes.',
            'Restart setup after changing this value if you already signed in or loaded environments.'
        ) `
        -PromptGuidanceDocRelativePath $HelpDocRelativePath `
        -PromptGuidanceRef $HelpRef
    # A row action returns an object instead of an index. This menu has no actions,
    # but treating any non-numeric result as cancel keeps the caller contract safe.
    if ($null -eq $selection -or $selection -isnot [System.ValueType]) {
        return [pscustomobject]@{
            Changed       = $false
            Name          = [string]$current.Name
            Configuration = $current
        }
    }

    $selectedName = $names[[int]$selection]
    $changed = $selectedName -ne $current.Name
    $configuration = Get-AlmCloudConfiguration -Cloud $selectedName
    $script:SetupCloudConfiguration = $configuration
    if ($changed) {
        # Discovery and Entra lookups are cached per process and keyed by tenant,
        # not cloud, so results from the previous cloud must not stay selectable.
        foreach ($cacheName in @(
                'dataverseEnvironmentCatalog'
                'powerPlatformEnvironmentCatalog'
                'entraApplicationCache'
                'entraIdApplicationManagementStateCache'
                'entraIdApplicationManagementCache'
            )) {
            Remove-Variable -Name $cacheName -Scope Script -ErrorAction SilentlyContinue
        }
        Write-Host "Cloud changed to $(Get-SetupCloudConfigurationSummary -Cloud $configuration). Later setup requests use this cloud." -ForegroundColor Yellow
    }
    return [pscustomobject]@{
        Changed       = $changed
        Name          = $selectedName
        Configuration = $configuration
    }
}

function Get-SetupDataverseEnvironmentDiscovery {
    <#
    .SYNOPSIS
        Calls Get-DataverseEnvironment with the configured discovery service.
    .DESCRIPTION
        The Dataverse module releases before cloud-aware discovery expose the
        default public discovery service. Public cloud keeps working with those
        versions; a non-public cloud fails with an update instruction instead of
        silently listing public environments.
    .PARAMETER AccessToken
        Script block that returns a token for the discovery resource.
    .PARAMETER Cloud
        Cloud configuration from Get-SetupCloudConfiguration.
    #>
    [OutputType([object[]])]
    param(
        [Parameter(Mandatory)][scriptblock]$AccessToken,
        [Parameter(Mandatory)][pscustomobject]$Cloud
    )

    $command = Get-Command Get-DataverseEnvironment -ErrorAction Stop
    $parameters = @{ AccessToken = $AccessToken }
    if ($command.Parameters.ContainsKey('DiscoveryServiceUrl')) {
        $parameters.DiscoveryServiceUrl = $Cloud.DiscoveryServiceUrl
    }
    elseif ($Cloud.Name -ne 'public') {
        throw "The installed Rnwood.Dataverse.Data.PowerShell version does not support -DiscoveryServiceUrl. Update the module to a version with cloud-aware Dataverse environment discovery before using cloud '$($Cloud.Name)'."
    }

    return @(Get-DataverseEnvironment @parameters)
}
