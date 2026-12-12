# Keep the endpoint mapping in sync with pipelines/scripts/cloud-configuration.ps1.
# Setup installers embed only setup files, while pipeline artifacts embed only the
# pipeline scripts, so both copies are required at runtime.

if (-not (Get-Variable -Name SetupCloudConfiguration -Scope Script -ErrorAction SilentlyContinue)) {
    $script:SetupCloudConfiguration = $null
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
        PSCustomObject with Name, PowerPlatformApiUrl, BapApiUrl, DiscoveryServiceUrl,
        AuthorityHost, AuthorityHostWithSlash, AzureEnvironment, PacCloud and
        PowerAppsServiceResource.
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
                AzureEnvironment = 'AzureCloud'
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
                AzureEnvironment = 'AzureCloud'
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
                AzureEnvironment = 'AzureCloud'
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
                AzureEnvironment = 'AzureUSGovernment'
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
                AzureEnvironment = 'AzureUSGovernment'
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
                AzureEnvironment = 'AzureUSGovernment'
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
                AzureEnvironment = 'AzureChinaCloud'
                PacCloud = 'China'
                PowerAppsServiceResource = 'https://service.powerapps.cn/'
            }
        }
    }

    return [pscustomobject]@{
        Name                  = $name
        PowerPlatformApiUrl   = $values.PowerPlatformApiUrl
        PowerPlatformApiScope = "$($values.PowerPlatformApiUrl)/.default"
        BapApiUrl             = $values.BapApiUrl
        BapApiScope           = "$($values.BapApiUrl)/.default"
        DiscoveryServiceUrl   = $values.DiscoveryServiceUrl
        AuthorityHost         = $values.AuthorityHost
        AuthorityHostWithSlash = "$($values.AuthorityHost)/"
        AzureEnvironment      = $values.AzureEnvironment
        PacCloud              = $values.PacCloud
        PowerAppsServiceResource = $values.PowerAppsServiceResource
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
        environment variable, then public. Setup does not prompt for this value;
        a new repository starts on public, and reruns read the committed setting.
    .PARAMETER ConfigPath
        Optional alm-config.psd1 path to read before probing the current directory.
    #>
    [OutputType([pscustomobject])]
    param(
        [Parameter()][string]$ConfigPath
    )

    $cachedCloud = Get-Variable -Name SetupCloudConfiguration -Scope Script -ErrorAction SilentlyContinue
    if ($null -ne $cachedCloud -and $null -ne $cachedCloud.Value) {
        return $cachedCloud.Value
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
