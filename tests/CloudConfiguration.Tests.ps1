BeforeAll {
    $repoRoot = Split-Path $PSScriptRoot -Parent
    . (Join-Path $repoRoot 'pipelines/scripts/cloud-configuration.ps1')
}

Describe 'Cloud configuration' {
    It 'maps <Name> to its service endpoints' -ForEach @(
        @{
            Name = 'public'
            PowerPlatformApiUrl = 'https://api.powerplatform.com'
            BapApiUrl = 'https://api.bap.microsoft.com'
            DiscoveryServiceUrl = 'https://globaldisco.crm.dynamics.com'
            AuthorityHost = 'https://login.microsoftonline.com'
            AzureEnvironment = 'AzureCloud'
            PacCloud = 'Public'
        }
        @{
            Name = 'test'
            PowerPlatformApiUrl = 'https://api.test.powerplatform.com'
            BapApiUrl = 'https://test.api.bap.microsoft.com'
            DiscoveryServiceUrl = 'https://globaldisco.crm.dynamics.com'
            AuthorityHost = 'https://login.microsoftonline.com'
            AzureEnvironment = 'AzureCloud'
            PacCloud = 'Public'
        }
        @{
            Name = 'preprod'
            PowerPlatformApiUrl = 'https://api.preprod.powerplatform.com'
            BapApiUrl = 'https://preprod.api.bap.microsoft.com'
            DiscoveryServiceUrl = 'https://globaldisco.crm.dynamics.com'
            AuthorityHost = 'https://login.microsoftonline.com'
            AzureEnvironment = 'AzureCloud'
            PacCloud = 'Public'
        }
        @{
            Name = 'usgov'
            PowerPlatformApiUrl = 'https://api.gov.powerplatform.microsoft.us'
            BapApiUrl = 'https://gov.api.bap.microsoft.us'
            DiscoveryServiceUrl = 'https://globaldisco.crm9.dynamics.com'
            AuthorityHost = 'https://login.microsoftonline.us'
            AzureEnvironment = 'AzureUSGovernment'
            PacCloud = 'UsGov'
        }
        @{
            Name = 'usgovhigh'
            PowerPlatformApiUrl = 'https://api.high.powerplatform.microsoft.us'
            BapApiUrl = 'https://high.api.bap.microsoft.us'
            DiscoveryServiceUrl = 'https://globaldisco.crm.microsoftdynamics.us'
            AuthorityHost = 'https://login.microsoftonline.us'
            AzureEnvironment = 'AzureUSGovernment'
            PacCloud = 'UsGovHigh'
        }
        @{
            Name = 'usgovdod'
            PowerPlatformApiUrl = 'https://api.appsplatform.us'
            BapApiUrl = 'https://api.bap.appsplatform.us'
            DiscoveryServiceUrl = 'https://globaldisco.crm.appsplatform.us'
            AuthorityHost = 'https://login.microsoftonline.us'
            AzureEnvironment = 'AzureUSGovernment'
            PacCloud = 'UsGovDod'
        }
        @{
            Name = 'china'
            PowerPlatformApiUrl = 'https://api.powerplatform.partner.microsoftonline.cn'
            BapApiUrl = 'https://api.bap.partner.microsoftonline.cn'
            DiscoveryServiceUrl = 'https://globaldisco.crm.dynamics.cn'
            AuthorityHost = 'https://login.chinacloudapi.cn'
            AzureEnvironment = 'AzureChinaCloud'
            PacCloud = 'China'
        }
    ) {
        $configuration = Get-AlmCloudConfiguration -Cloud $Name

        $configuration.Name | Should -Be $Name
        $configuration.PowerPlatformApiUrl | Should -Be $PowerPlatformApiUrl
        $configuration.PowerPlatformApiScope | Should -Be "$PowerPlatformApiUrl/.default"
        $configuration.BapApiUrl | Should -Be $BapApiUrl
        $configuration.BapApiScope | Should -Be "$BapApiUrl/.default"
        $configuration.DiscoveryServiceUrl | Should -Be $DiscoveryServiceUrl
        $configuration.AuthorityHost | Should -Be $AuthorityHost
        $configuration.AuthorityHostWithSlash | Should -Be "$AuthorityHost/"
        $configuration.AzureEnvironment | Should -Be $AzureEnvironment
        $configuration.PacCloud | Should -Be $PacCloud
    }

    It 'normalizes names and defaults empty values to public' {
        (Resolve-AlmCloudName -Cloud ' USGOV ') | Should -Be 'usgov'
        (Get-AlmCloudConfiguration -Cloud '').Name | Should -Be 'public'
        (Get-AlmCloudConfiguration).Name | Should -Be 'public'
    }

    It 'rejects unsupported cloud names' {
        { Resolve-AlmCloudName -Cloud 'moon' } | Should -Throw "*cloud 'moon' is invalid*"
    }

    It 'reads the cloud from merged configuration' {
        (Get-AlmConfiguredCloud -Config @{ cloud = 'usgovhigh' }).Name | Should -Be 'usgovhigh'
        (Get-AlmConfiguredCloud -Config @{}).Name | Should -Be 'public'
        (Get-AlmConfiguredCloud -Config $null).Name | Should -Be 'public'
    }
}

Describe 'Setup cloud configuration' {
    BeforeAll {
        . (Join-Path $repoRoot 'setup/common/cloud-configuration.ps1')
    }

    BeforeEach {
        Remove-Variable -Name SetupCloudConfiguration -Scope Script -ErrorAction SilentlyContinue
        [Environment]::SetEnvironmentVariable('ALM_CLOUD', $null)
    }

    AfterEach {
        [Environment]::SetEnvironmentVariable('ALM_CLOUD', $null)
        Remove-Variable -Name SetupCloudConfiguration -Scope Script -ErrorAction SilentlyContinue
        Remove-Item Function:\Get-DataverseEnvironment -ErrorAction SilentlyContinue
    }

    It 'maps every cloud in the setup copy' {
        foreach ($name in Get-AlmCloudNames) {
            $configuration = Get-AlmCloudConfiguration -Cloud $name
            $configuration.Name | Should -Be $name
            $configuration.PowerPlatformApiUrl | Should -Not -BeNullOrEmpty
            $configuration.BapApiUrl | Should -Not -BeNullOrEmpty
            $configuration.DiscoveryServiceUrl | Should -Not -BeNullOrEmpty
        }
    }

    It 'reads cloud from an explicit configuration path' {
        $configPath = Join-Path $TestDrive 'alm-config.psd1'
        Set-Content -LiteralPath $configPath -Value "@{ cloud = 'usgov' }"

        $configuration = Get-SetupCloudConfiguration -ConfigPath $configPath

        $configuration.Name | Should -Be 'usgov'
    }

    It 'falls back to ALM_CLOUD when no configuration exists' {
        [Environment]::SetEnvironmentVariable('ALM_CLOUD', 'china')

        (Get-SetupCloudConfiguration -ConfigPath (Join-Path $TestDrive 'missing.psd1')).Name | Should -Be 'china'
    }

    It 'caches the cloud set from merged configuration' {
        $configuration = Initialize-SetupCloudConfiguration -Config @{ cloud = 'usgovhigh' }

        $configuration.Name | Should -Be 'usgovhigh'
        (Get-SetupCloudConfiguration -ConfigPath (Join-Path $TestDrive 'missing.psd1')).Name | Should -Be 'usgovhigh'
    }

    It 'passes the discovery service URL when the module supports it' {
        function Get-DataverseEnvironment {
            [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'AccessToken', Justification = 'Mock command signature; Pester inspects these arguments.')]
            param($AccessToken, [string]$DiscoveryServiceUrl)
            [pscustomobject]@{ DiscoveryServiceUrl = $DiscoveryServiceUrl }
        }
        $cloud = Get-AlmCloudConfiguration -Cloud 'usgov'

        $result = @(Get-SetupDataverseEnvironmentDiscovery -AccessToken { 'token' } -Cloud $cloud)

        $result[0].DiscoveryServiceUrl | Should -Be $cloud.DiscoveryServiceUrl
    }

    It 'rejects non-public discovery when the module lacks the parameter' {
        function Get-DataverseEnvironment {
            [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'AccessToken', Justification = 'Mock command signature; Pester inspects these arguments.')]
            param($AccessToken)
            @()
        }
        $cloud = Get-AlmCloudConfiguration -Cloud 'usgov'

        { Get-SetupDataverseEnvironmentDiscovery -AccessToken { 'token' } -Cloud $cloud } |
            Should -Throw '*does not support -DiscoveryServiceUrl*'
    }

    It 'keeps public discovery working without the parameter' {
        function Get-DataverseEnvironment {
            [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'AccessToken', Justification = 'Mock command signature; Pester inspects these arguments.')]
            param($AccessToken)
            [pscustomobject]@{ Name = 'public' }
        }
        $cloud = Get-AlmCloudConfiguration -Cloud 'public'

        @(Get-SetupDataverseEnvironmentDiscovery -AccessToken { 'token' } -Cloud $cloud)[0].Name | Should -Be 'public'
    }
}
