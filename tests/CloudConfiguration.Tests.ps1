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
            GraphApiUrl = 'https://graph.microsoft.com'
            EnvironmentApiHost = 'environment.api.powerplatform.com'
            AzureEnvironment = 'AzureCloud'
            PacCloud = 'Public'
        }
        @{
            Name = 'test'
            PowerPlatformApiUrl = 'https://api.test.powerplatform.com'
            BapApiUrl = 'https://test.api.bap.microsoft.com'
            DiscoveryServiceUrl = 'https://globaldisco.crm.dynamics.com'
            AuthorityHost = 'https://login.microsoftonline.com'
            GraphApiUrl = 'https://graph.microsoft.com'
            EnvironmentApiHost = 'environment.api.test.powerplatform.com'
            AzureEnvironment = 'AzureCloud'
            PacCloud = 'Public'
        }
        @{
            Name = 'preprod'
            PowerPlatformApiUrl = 'https://api.preprod.powerplatform.com'
            BapApiUrl = 'https://preprod.api.bap.microsoft.com'
            DiscoveryServiceUrl = 'https://globaldisco.crm.dynamics.com'
            AuthorityHost = 'https://login.microsoftonline.com'
            GraphApiUrl = 'https://graph.microsoft.com'
            EnvironmentApiHost = 'environment.api.preprod.powerplatform.com'
            AzureEnvironment = 'AzureCloud'
            PacCloud = 'Public'
        }
        @{
            Name = 'usgov'
            PowerPlatformApiUrl = 'https://api.gov.powerplatform.microsoft.us'
            BapApiUrl = 'https://gov.api.bap.microsoft.us'
            DiscoveryServiceUrl = 'https://globaldisco.crm9.dynamics.com'
            AuthorityHost = 'https://login.microsoftonline.us'
            GraphApiUrl = 'https://graph.microsoft.us'
            EnvironmentApiHost = 'environment.api.gov.powerplatform.microsoft.us'
            AzureEnvironment = 'AzureUSGovernment'
            PacCloud = 'UsGov'
        }
        @{
            Name = 'usgovhigh'
            PowerPlatformApiUrl = 'https://api.high.powerplatform.microsoft.us'
            BapApiUrl = 'https://high.api.bap.microsoft.us'
            DiscoveryServiceUrl = 'https://globaldisco.crm.microsoftdynamics.us'
            AuthorityHost = 'https://login.microsoftonline.us'
            GraphApiUrl = 'https://graph.microsoft.us'
            EnvironmentApiHost = 'environment.api.high.powerplatform.microsoft.us'
            AzureEnvironment = 'AzureUSGovernment'
            PacCloud = 'UsGovHigh'
        }
        @{
            Name = 'usgovdod'
            PowerPlatformApiUrl = 'https://api.appsplatform.us'
            BapApiUrl = 'https://api.bap.appsplatform.us'
            DiscoveryServiceUrl = 'https://globaldisco.crm.appsplatform.us'
            AuthorityHost = 'https://login.microsoftonline.us'
            GraphApiUrl = 'https://graph.microsoft.us'
            EnvironmentApiHost = 'environment.api.appsplatform.us'
            AzureEnvironment = 'AzureUSGovernment'
            PacCloud = 'UsGovDod'
        }
        @{
            Name = 'china'
            PowerPlatformApiUrl = 'https://api.powerplatform.partner.microsoftonline.cn'
            BapApiUrl = 'https://api.bap.partner.microsoftonline.cn'
            DiscoveryServiceUrl = 'https://globaldisco.crm.dynamics.cn'
            AuthorityHost = 'https://login.chinacloudapi.cn'
            GraphApiUrl = 'https://microsoftgraph.chinacloudapi.cn'
            EnvironmentApiHost = 'environment.api.powerplatform.partner.microsoftonline.cn'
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
        $configuration.GraphApiUrl | Should -Be $GraphApiUrl
        $configuration.GraphApiBaseUrl | Should -Be "$GraphApiUrl/v1.0"
        $configuration.EnvironmentApiHost | Should -Be $EnvironmentApiHost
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
        $script:SetupCloudConfiguration = $null
        [Environment]::SetEnvironmentVariable('ALM_CLOUD', $null)
    }

    AfterEach {
        [Environment]::SetEnvironmentVariable('ALM_CLOUD', $null)
        $script:SetupCloudConfiguration = $null
        $script:dataverseEnvironmentCatalog = $null
        Remove-Item Function:\Get-DataverseEnvironment -ErrorAction SilentlyContinue
        Remove-Item Function:\Select-FromMenu -ErrorAction SilentlyContinue
    }

    It 'maps every cloud in the setup copy' {
        foreach ($name in Get-AlmCloudNames) {
            $configuration = Get-AlmCloudConfiguration -Cloud $name
            $configuration.Name | Should -Be $name
            $configuration.PowerPlatformApiUrl | Should -Not -BeNullOrEmpty
            $configuration.BapApiUrl | Should -Not -BeNullOrEmpty
            $configuration.DiscoveryServiceUrl | Should -Not -BeNullOrEmpty
            $configuration.GraphApiUrl | Should -Not -BeNullOrEmpty
            $configuration.EnvironmentApiHost | Should -Be "environment.$(([uri]$configuration.PowerPlatformApiUrl).Host)"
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
        function Get-TestDataverseEnvironmentWithDiscoveryUrl {
            [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'AccessToken', Justification = 'Mock command signature; Pester inspects these arguments.')]
            param($AccessToken, [string]$DiscoveryServiceUrl)
            [pscustomobject]@{ DiscoveryServiceUrl = $DiscoveryServiceUrl }
        }
        Set-Item -Path 'Function:Get-DataverseEnvironment' -Value (Get-Command -Name Get-TestDataverseEnvironmentWithDiscoveryUrl -CommandType Function).ScriptBlock
        $cloud = Get-AlmCloudConfiguration -Cloud 'usgov'

        $result = @(Get-SetupDataverseEnvironmentDiscovery -AccessToken { 'token' } -Cloud $cloud)

        $result[0].DiscoveryServiceUrl | Should -Be $cloud.DiscoveryServiceUrl
    }

    It 'rejects non-public discovery when the module lacks the parameter' {
        function Get-TestDataverseEnvironmentWithoutDiscoveryUrl {
            [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'AccessToken', Justification = 'Mock command signature; Pester inspects these arguments.')]
            param($AccessToken)
            @()
        }
        Set-Item -Path 'Function:Get-DataverseEnvironment' -Value (Get-Command -Name Get-TestDataverseEnvironmentWithoutDiscoveryUrl -CommandType Function).ScriptBlock
        $cloud = Get-AlmCloudConfiguration -Cloud 'usgov'

        { Get-SetupDataverseEnvironmentDiscovery -AccessToken { 'token' } -Cloud $cloud } |
            Should -Throw '*does not support -DiscoveryServiceUrl*'
    }

    It 'summarizes tested and untested cloud choices' {
        Get-SetupCloudConfigurationSummary -Cloud (Get-AlmCloudConfiguration -Cloud 'public') | Should -Be 'Public cloud (public)'
        Get-SetupCloudConfigurationSummary -Cloud 'usgov' | Should -Be 'US Government GCC (usgov) (not tested)'
    }

    It 'updates the cached cloud and clears discovery when the editor changes it' {
        $script:dataverseEnvironmentCatalog = @([pscustomobject]@{ Name = 'stale' })
        $script:entraApplicationCache = @{ stale = $true }
        function Select-TestCloudOptionUsgov {
            [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'Title', Justification = 'Mock command signature; Pester inspects these arguments.')]
            [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'Items', Justification = 'Mock command signature; Pester inspects these arguments.')]
            [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'ItemHelp', Justification = 'Mock command signature; Pester inspects these arguments.')]
            [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'PromptGuidanceLines', Justification = 'Mock command signature; Pester inspects these arguments.')]
            [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'PromptGuidanceDocRelativePath', Justification = 'Mock command signature; Pester inspects these arguments.')]
            [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'PromptGuidanceRef', Justification = 'Mock command signature; Pester inspects these arguments.')]
            param($Title, $Items, $ItemHelp, $PromptGuidanceLines, $PromptGuidanceDocRelativePath, $PromptGuidanceRef)
            # US Government GCC is the fourth supported cloud.
            return 3
        }
        Set-Item -Path 'Function:Select-FromMenu' -Value (Get-Command -Name Select-TestCloudOptionUsgov -CommandType Function).ScriptBlock

        $result = Invoke-SetupCloudConfigurationEditor -CurrentCloud 'public'

        $result.Changed | Should -BeTrue
        $result.Name | Should -Be 'usgov'
        $result.Configuration.Name | Should -Be 'usgov'
        (Get-SetupCloudConfiguration -ConfigPath (Join-Path $TestDrive 'missing.psd1')).Name | Should -Be 'usgov'
        (Get-Variable -Name dataverseEnvironmentCatalog -Scope Script -ErrorAction SilentlyContinue) | Should -BeNullOrEmpty
        (Get-Variable -Name entraApplicationCache -Scope Script -ErrorAction SilentlyContinue) | Should -BeNullOrEmpty
    }

    It 'leaves the cached cloud unchanged when the editor is cancelled' {
        function Select-TestCloudOptionCancelled {
            [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'Title', Justification = 'Mock command signature; Pester inspects these arguments.')]
            [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'Items', Justification = 'Mock command signature; Pester inspects these arguments.')]
            [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'ItemHelp', Justification = 'Mock command signature; Pester inspects these arguments.')]
            [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'PromptGuidanceLines', Justification = 'Mock command signature; Pester inspects these arguments.')]
            [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'PromptGuidanceDocRelativePath', Justification = 'Mock command signature; Pester inspects these arguments.')]
            [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'PromptGuidanceRef', Justification = 'Mock command signature; Pester inspects these arguments.')]
            param($Title, $Items, $ItemHelp, $PromptGuidanceLines, $PromptGuidanceDocRelativePath, $PromptGuidanceRef)
            return $null
        }
        Set-Item -Path 'Function:Select-FromMenu' -Value (Get-Command -Name Select-TestCloudOptionCancelled -CommandType Function).ScriptBlock
        $null = Initialize-SetupCloudConfiguration -Config @{ cloud = 'china' }

        $result = Invoke-SetupCloudConfigurationEditor -CurrentCloud 'china'

        $result.Changed | Should -BeFalse
        $result.Name | Should -Be 'china'
        (Get-SetupCloudConfiguration -ConfigPath (Join-Path $TestDrive 'missing.psd1')).Name | Should -Be 'china'
    }

    It 'writes only a cloud that differs from the committed value' {
        $settings = [ordered]@{}
        $null = Initialize-SetupCloudConfiguration -Config @{ cloud = 'usgov' }

        (Set-SetupCloudConfigurationSetting -Settings $settings -CommittedCloudName 'public') | Should -BeTrue
        $settings['cloud'] | Should -Be 'usgov'

        $null = Initialize-SetupCloudConfiguration -Config @{ cloud = 'public' }
        $settings = [ordered]@{ cloud = 'usgov' }
        (Set-SetupCloudConfigurationSetting -Settings $settings -CommittedCloudName 'usgov') | Should -BeTrue
        $settings['cloud'] | Should -Be 'public'

        $null = Initialize-SetupCloudConfiguration -Config @{ cloud = 'usgov' }
        $settings = [ordered]@{ cloud = 'usgov' }
        (Set-SetupCloudConfigurationSetting -Settings $settings -CommittedCloudName 'usgov') | Should -BeFalse
        $settings.Contains('cloud') | Should -BeFalse
    }

    It 'keeps public discovery working without the parameter' {
        function Get-TestDataverseEnvironmentPublic {
            [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'AccessToken', Justification = 'Mock command signature; Pester inspects these arguments.')]
            param($AccessToken)
            [pscustomobject]@{ Name = 'public' }
        }
        Set-Item -Path 'Function:Get-DataverseEnvironment' -Value (Get-Command -Name Get-TestDataverseEnvironmentPublic -CommandType Function).ScriptBlock
        $cloud = Get-AlmCloudConfiguration -Cloud 'public'

        @(Get-SetupDataverseEnvironmentDiscovery -AccessToken { 'token' } -Cloud $cloud)[0].Name | Should -Be 'public'
    }
}

Describe 'Cloud configuration copies' {
    It 'keeps the pipeline and setup endpoint mappings identical' {
        . (Join-Path $repoRoot 'pipelines/scripts/cloud-configuration.ps1')
        $pipelineConfigurations = @{}
        foreach ($name in Get-AlmCloudNames) {
            $pipelineConfigurations[$name] = Get-AlmCloudConfiguration -Cloud $name
        }

        . (Join-Path $repoRoot 'setup/common/cloud-configuration.ps1')
        $properties = @(
            'Name', 'PowerPlatformApiUrl', 'PowerPlatformApiScope', 'EnvironmentApiHost',
            'BapApiUrl', 'BapApiScope', 'DiscoveryServiceUrl', 'AuthorityHost',
            'AuthorityHostWithSlash', 'GraphApiUrl', 'GraphApiBaseUrl',
            'AzureEnvironment', 'PacCloud', 'PowerAppsServiceResource'
        )
        foreach ($name in Get-AlmCloudNames) {
            $setupConfiguration = Get-AlmCloudConfiguration -Cloud $name
            foreach ($property in $properties) {
                $setupConfiguration.$property | Should -Be $pipelineConfigurations[$name].$property `
                    -Because "cloud '$name' must map '$property' identically in both runtime copies"
            }
        }
    }
}
