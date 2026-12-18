if (-not (Get-Variable -Name AlmCloudConfiguration -Scope Script -ErrorAction SilentlyContinue)) {
    $script:AlmCloudConfiguration = $null
}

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
        GraphApiBaseUrl, AzureEnvironment, PacCloud, PowerAppsServiceResource,
        FabricApiUrl and FabricApiScope. Fabric endpoints are populated only for the
        public cloud until other cloud endpoints are verified.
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

    # Fabric workspace deployment is currently verified only for the public cloud.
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
