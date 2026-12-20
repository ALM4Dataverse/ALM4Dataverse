BeforeAll {
    $script:repositoryRoot = Split-Path $PSScriptRoot -Parent
    . (Join-Path $script:repositoryRoot 'pipelines/scripts/cloud-configuration.ps1')
    . (Join-Path $script:repositoryRoot 'pipelines/scripts/d365-apps.ps1')
    . (Join-Path $script:repositoryRoot 'pipelines/scripts/environment-analysis/d365-apps.ps1')
    . (Join-Path $script:repositoryRoot 'pipelines/scripts/environment-analysis/report/common.ps1')
    . (Join-Path $script:repositoryRoot 'pipelines/scripts/environment-analysis/report/d365-apps-impact.ps1')

    function Get-PowerPlatformApiAccessToken { return '' }
    function Get-DataverseWhoAmI { return $null }
    function Resolve-PowerPlatformEnvironmentId {
        param($OrganizationId, $AccessToken, $DataverseUrl)
        $null = @($OrganizationId, $AccessToken, $DataverseUrl)
        return ''
    }
}

Describe 'Dynamics 365 app configuration and versions' {
    It 'validates requirements and compares numeric versions' {
        $config = @{
            d365Apps = @(
                @{ uniqueName = 'msdyn_SalesApp'; minimumVersion = '1.2.3.4' }
                @{ uniqueName = 'Contoso_App' }
            )
        }

        $apps = @(Get-AlmD365AppConfiguration -Config $config)

        $apps.Count | Should -Be 2
        $apps[0].MinimumVersion | Should -Be '1.2.3.4'
        $apps[1].MinimumVersion | Should -BeNullOrEmpty
        @(Get-AlmD365AppConfiguration -Config @{ d365Apps = @(@{ uniqueName = 'SingleApp'; minimumVersion = '1.0' }) }).Count |
            Should -Be 1
        @(Get-AlmD365AppConfiguration -Config @{ d365Apps = @() }).Count | Should -Be 0
        (Compare-AlmD365AppVersion -Left '1.2.3' -Right '1.2.3.1') | Should -BeLessThan 0
        (Compare-AlmD365AppVersion -Left '1.2.3.4' -Right '1.2.3.4') | Should -Be 0
        { Get-AlmD365AppConfiguration -Config $config -RequireMinimumVersion } | Should -Throw '*Run EXPORT*'
        { ConvertTo-AlmD365AppVersion -Version '1.2.invalid' } | Should -Throw '*is invalid*'
    }

    It 'rejects malformed, duplicate, and unsupported app declarations' {
        { Get-AlmD365AppConfiguration -Config @{ d365Apps = 'msdyn_SalesApp' } } | Should -Throw '*array of hashtables*'
        { Get-AlmD365AppConfiguration -Config @{ d365Apps = @('msdyn_SalesApp', 'Contoso_App') } } | Should -Throw '*entry 1*'
        { Get-AlmD365AppConfiguration -Config @{ d365Apps = @(@{ uniqueName = 'bad/name' }) } } | Should -Throw '*uniqueName*'
        { Get-AlmD365AppConfiguration -Config @{ d365Apps = @(@{ uniqueName = 'App'; extra = 'value' }) } } | Should -Throw '*unsupported property*'
        { Get-AlmD365AppConfiguration -Config @{ d365Apps = @(@{ uniqueName = 'App' }, @{ uniqueName = 'app' }) } } | Should -Throw '*duplicate*'
    }

    It 'reads dictionary and object properties and requires the API package list' {
        (Get-AlmD365AppPropertyValue -InputObject ([pscustomobject]@{ version = '2.0.0.0' }) -Name @('version')) |
            Should -Be '2.0.0.0'
        (Get-AlmD365AppPropertyValue -InputObject @{ packageVersion = '3.0.0.0' } -Name @('version', 'packageVersion')) |
            Should -Be '3.0.0.0'
        (Get-AlmD365AppPropertyValue -InputObject $null -Name @('version')) | Should -BeNullOrEmpty

        Mock Invoke-RestMethod {
            [pscustomobject]@{
                value = @(
                    [pscustomobject]@{
                        packageUniqueName = 'msdyn_SalesApp'
                        packageVersion = '1.0.0.1'
                        state = 'Installed'
                        customHandleUpgrade = $false
                    }
                    @{ uniqueName = 'Contoso_App'; version = '2.0.0.0'; errorDetails = @{ message = 'prior error' } }
                    @{ uniqueName = ''; version = '1.0.0.0' }
                )
            }
        }

        $packages = @(Get-AlmD365AppPackageList -EnvironmentId 'environment-id' -State Installed -AccessToken 'token')

        $packages.Count | Should -Be 2
        $packages[0].UniqueName | Should -Be 'msdyn_SalesApp'
        $packages[0].Version | Should -Be '1.0.0.1'
        $packages[1].Error | Should -Be 'prior error'
        Should -Invoke Invoke-RestMethod -Times 1 -Exactly -ParameterFilter {
            $Uri -like '*applicationPackages?appInstallState=Installed*' -and $Method -eq 'Get'
        }

        Mock Invoke-RestMethod { [pscustomobject]@{} }
        { Get-AlmD365AppPackageList -EnvironmentId 'environment-id' -State NotInstalled -AccessToken 'token' } |
            Should -Throw '*returned no*package list*'
    }

    It 'retries transient package-list reads with an explicit timeout' {
        $script:packageAttempts = 0
        Mock Start-Sleep {}
        Mock Invoke-RestMethod {
            $script:packageAttempts++
            if ($script:packageAttempts -lt 3) { throw 'transient app management failure' }
            [pscustomobject]@{
                value = @([pscustomobject]@{ uniqueName = 'SalesApp'; version = '2.0.0.0'; state = 'Installed' })
            }
        }

        $packages = @(Get-AlmD365AppPackageList -EnvironmentId 'environment-id' -State Installed -AccessToken 'token')

        $packages.Count | Should -Be 1
        $script:packageAttempts | Should -Be 3
        Should -Invoke Invoke-RestMethod -Times 3 -Exactly -ParameterFilter {
            $Method -eq 'Get' -and $TimeoutSec -eq 30
        }
    }

    It 'resolves a Power Platform environment from the Dataverse organization' {
        Mock Get-PowerPlatformApiAccessToken { 'api-token' }
        Mock Get-DataverseWhoAmI { [pscustomobject]@{ OrganizationId = 'organization-id' } }
        Mock Resolve-PowerPlatformEnvironmentId { 'environment-id' }

        $context = Get-AlmD365AppEnvironmentContext

        $context.EnvironmentId | Should -Be 'environment-id'
        $context.AccessToken | Should -Be 'api-token'
        Should -Invoke Resolve-PowerPlatformEnvironmentId -Times 1 -Exactly -ParameterFilter {
            $OrganizationId -eq 'organization-id' -and $AccessToken -eq 'api-token'
        }

        Mock Get-DataverseWhoAmI { [pscustomobject]@{ OrganizationId = '' } }
        { Get-AlmD365AppEnvironmentContext } | Should -Throw '*no organization ID*'
    }

    It 'plans satisfied, install, upgrade, unavailable, busy, and custom-upgrade packages' {
        $applications = @(
            [pscustomobject]@{ UniqueName = 'Satisfied'; MinimumVersion = '2.0.0.0' }
            [pscustomobject]@{ UniqueName = 'Install'; MinimumVersion = '1.0.0.0' }
            [pscustomobject]@{ UniqueName = 'Upgrade'; MinimumVersion = '2.0.0.0' }
            [pscustomobject]@{ UniqueName = 'Unavailable'; MinimumVersion = '3.0.0.0' }
            [pscustomobject]@{ UniqueName = 'Busy'; MinimumVersion = '2.0.0.0' }
            [pscustomobject]@{ UniqueName = 'Custom'; MinimumVersion = '2.0.0.0' }
        )
        $installed = @(
            [pscustomobject]@{ UniqueName = 'Satisfied'; Version = '2.0.0.0'; State = 'Installed' }
            [pscustomobject]@{ UniqueName = 'Upgrade'; Version = '1.0.0.0'; State = 'Installed' }
            [pscustomobject]@{ UniqueName = 'Busy'; Version = '1.0.0.0'; State = 'Installing' }
            [pscustomobject]@{ UniqueName = 'Custom'; Version = '1.0.0.0'; State = 'Installed'; CustomHandleUpgrade = $true }
        )
        $available = @(
            [pscustomobject]@{ UniqueName = 'Install'; Version = '1.0.0.0' }
            [pscustomobject]@{ UniqueName = 'Upgrade'; Version = '1.5.0.0' }
            [pscustomobject]@{ UniqueName = 'Upgrade'; Version = '2.0.0.0' }
            [pscustomobject]@{ UniqueName = 'Custom'; Version = '2.0.0.0' }
        )

        $plan = @(Get-AlmD365AppDeploymentPlan -Applications $applications -Installed $installed -Available $available)

        $plan[0].Status | Should -Be 'Satisfied'
        $plan[1].Operation | Should -Be 'Install'
        $plan[2].Operation | Should -Be 'Upgrade'
        $plan[2].AvailableVersion | Should -Be '2.0.0.0'
        $plan[3].Status | Should -Be 'Unavailable'
        $plan[4].Status | Should -Be 'Busy'
        $plan[5].Status | Should -Be 'CustomUpgradeRequired'
        { Get-AlmD365AppDeploymentPlan -Applications @([pscustomobject]@{ UniqueName = 'NoMinimum'; MinimumVersion = '' }) } |
            Should -Throw '*no minimumVersion*'
        { Get-AlmD365AppDeploymentPlan `
                -Applications @([pscustomobject]@{ UniqueName = 'BadAvailable'; MinimumVersion = '1.0' }) `
                -Available @([pscustomobject]@{ UniqueName = 'BadAvailable'; Version = 'invalid' }) } |
            Should -Throw '*Available version*'
    }
}

Describe 'Dynamics 365 app deployment' {
    It 'polls a successful install and verifies the installed minimum' {
        Mock Invoke-RestMethod {
            if ($Method -eq 'Post') {
                return @{ lastOperation = @{ operationId = 'operation-id' } }
            }
            if ($Uri -like '*/operations/*') {
                return @{ status = 'Succeeded'; statusMessage = 'completed' }
            }
            return @{ value = @(@{ uniqueName = 'SalesApp'; version = '2.0.0.0'; state = 'Installed' }) }
        }
        Mock Start-Sleep {}

        $installed = Invoke-AlmD365AppPackageInstall `
            -EnvironmentId 'environment-id' `
            -UniqueName 'SalesApp' `
            -MinimumVersion '2.0.0.0' `
            -AccessToken 'token' `
            -TimeoutSeconds 10 `
            -PollIntervalSeconds 0

        $installed.Version | Should -Be '2.0.0.0'
        Should -Invoke Invoke-RestMethod -Times 1 -Exactly -ParameterFilter {
            $Method -eq 'Post' -and $Uri -like '*/applicationPackages/SalesApp/install*'
        }
    }

    It 'reports failed operations and supports a successful response without an operation ID' {
        Mock Invoke-RestMethod {
            if ($Method -eq 'Post') { return @{} }
            return @{ value = @(@{ uniqueName = 'SalesApp'; version = '2.0.0.0'; state = 'Installed' }) }
        }
        $installed = Invoke-AlmD365AppPackageInstall `
            -EnvironmentId 'environment-id' `
            -UniqueName 'SalesApp' `
            -MinimumVersion '2.0.0.0' `
            -AccessToken 'token' `
            -TimeoutSeconds 10 `
            -PollIntervalSeconds 0
        $installed.Version | Should -Be '2.0.0.0'

        Mock Invoke-RestMethod {
            if ($Method -eq 'Post') { return @{ lastOperation = @{ operationId = 'operation-id' } } }
            return @{ status = 'Failed'; error = @{ message = 'package setup failed' } }
        }
        { Invoke-AlmD365AppPackageInstall `
                -EnvironmentId 'environment-id' `
                -UniqueName 'SalesApp' `
                -MinimumVersion '2.0.0.0' `
                -AccessToken 'token' `
                -TimeoutSeconds 10 `
                -PollIntervalSeconds 0 } |
            Should -Throw '*package setup failed*'
    }

    It 'surfaces a failed install without an operation ID even when no version is reported' {
        Mock Invoke-RestMethod {
            if ($Method -eq 'Post') { return @{} }
            return @{
                value = @(@{
                        uniqueName = 'SalesApp'
                        state = 'InstallFailed'
                        errorDetails = @{ message = 'package state failed' }
                    })
            }
        }
        Mock Start-Sleep {}

        { Invoke-AlmD365AppPackageInstall `
                -EnvironmentId 'environment-id' `
                -UniqueName 'SalesApp' `
                -MinimumVersion '2.0.0.0' `
                -AccessToken 'token' `
                -TimeoutSeconds 1 `
                -PollIntervalSeconds 0 } |
            Should -Throw '*InstallFailed*package state failed*'
    }

    It 'preflights all packages before installing and applies ready upgrades' {
        Mock Get-AlmD365AppPackageInventory {
            [pscustomobject]@{
                Installed = @()
                Available = @()
            }
        }
        Mock Invoke-AlmD365AppPackageInstall {}
        {
            Invoke-AlmD365AppDeployment `
                -Applications @(
                    [pscustomobject]@{ UniqueName = 'Available'; MinimumVersion = '1.0.0.0' }
                    [pscustomobject]@{ UniqueName = 'Missing'; MinimumVersion = '2.0.0.0' }
                ) `
                -EnvironmentId 'environment-id' `
                -AccessToken 'token'
        } | Should -Throw '*no app packages were installed*'
        Should -Invoke Invoke-AlmD365AppPackageInstall -Times 0

        Mock Get-AlmD365AppPackageInventory {
            [pscustomobject]@{
                Installed = @()
                Available = @([pscustomobject]@{ UniqueName = 'SalesApp'; Version = '2.0.0.0' })
            }
        }
        Invoke-AlmD365AppDeployment `
            -Applications @([pscustomobject]@{ UniqueName = 'SalesApp'; MinimumVersion = '1.0.0.0' }) `
            -EnvironmentId 'environment-id' `
            -AccessToken 'token'
        Should -Invoke Invoke-AlmD365AppPackageInstall -Times 1 -Exactly -ParameterFilter {
            $UniqueName -eq 'SalesApp' -and $MinimumVersion -eq '1.0.0.0'
        }
    }
}

Describe 'Dynamics 365 app export persistence' {
    It 'inserts and replaces app declarations without changing other config values' {
        $configPath = Join-Path $TestDrive 'alm-config.psd1'
        Set-Content -LiteralPath $configPath -Value "@{ solutions = @(); custom = 'retain' }" -NoNewline
        $applications = @([pscustomobject]@{ UniqueName = "O'Brien.App"; MinimumVersion = '1.2.3.4' })

        Set-AlmD365AppConfigurationInFile -ConfigPath $configPath -Applications $applications | Should -BeTrue
        $saved = Import-PowerShellDataFile -LiteralPath $configPath
        $saved.custom | Should -Be 'retain'
        $saved.d365Apps[0].uniqueName | Should -Be "O'Brien.App"
        $saved.d365Apps[0].minimumVersion | Should -Be '1.2.3.4'

        Set-AlmD365AppConfigurationInFile `
            -ConfigPath $configPath `
            -Applications @([pscustomobject]@{ UniqueName = 'New.App'; MinimumVersion = '2.0' }) |
            Should -BeTrue
        $saved = Import-PowerShellDataFile -LiteralPath $configPath
        $saved.d365Apps[0].uniqueName | Should -Be 'New.App'
        $saved.d365Apps[0].minimumVersion | Should -Be '2.0'
    }

    It 'exports only missing Dev versions and preserves explicit minimum versions' {
        $configPath = Join-Path $TestDrive 'alm-config.psd1'
        Set-Content -LiteralPath $configPath -Value "@{ d365Apps = @(@{ uniqueName = 'SalesApp' }, @{ uniqueName = 'CustomerService'; minimumVersion = '1.0.0.0' }) }" -NoNewline
        $config = @{
            d365Apps = @(
                @{ uniqueName = 'SalesApp' }
                @{ uniqueName = 'CustomerService'; minimumVersion = '1.0.0.0' }
            )
        }
        Mock Get-AlmD365AppEnvironmentContext { [pscustomobject]@{ EnvironmentId = 'dev-id'; AccessToken = 'token' } }
        Mock Get-AlmD365AppPackageInventory {
            [pscustomobject]@{
                Installed = @(
                    [pscustomobject]@{ UniqueName = 'SalesApp'; Version = '2.0.0.0' }
                    [pscustomobject]@{ UniqueName = 'CustomerService'; Version = '3.0.0.0' }
                )
                Available = @()
            }
        }

        $result = @(Export-AlmD365AppMinimumVersion -Config $config -SourceDirectory $TestDrive)

        $result[0].MinimumVersion | Should -Be '2.0.0.0'
        $result[1].MinimumVersion | Should -Be '1.0.0.0'
        (Import-PowerShellDataFile -LiteralPath $configPath).d365Apps[0].minimumVersion | Should -Be '2.0.0.0'
        $config.d365Apps[1].minimumVersion | Should -Be '1.0.0.0'

        Mock Get-AlmD365AppEnvironmentContext { throw 'unexpected API request' }
        $explicit = @{ d365Apps = @(@{ uniqueName = 'SalesApp'; minimumVersion = '2.0.0.0' }) }
        (Export-AlmD365AppMinimumVersion -Config $explicit -SourceDirectory $TestDrive)[0].MinimumVersion |
            Should -Be '2.0.0.0'
    }

    It 'fails when an app without an explicit minimum is not installed in Dev' {
        Mock Get-AlmD365AppEnvironmentContext { [pscustomobject]@{ EnvironmentId = 'dev-id'; AccessToken = 'token' } }
        Mock Get-AlmD365AppPackageInventory { [pscustomobject]@{ Installed = @(); Available = @() } }
        {
            Export-AlmD365AppMinimumVersion `
                -Config @{ d365Apps = @(@{ uniqueName = 'MissingApp' }) } `
                -SourceDirectory $TestDrive
        } | Should -Throw '*not installed in the connected development environment*'
    }

    It 'honors WhatIf without reading or changing the config file' {
        $configPath = Join-Path $TestDrive 'alm-config.psd1'
        Set-Content -LiteralPath $configPath -Value '@{}' -NoNewline

        Set-AlmD365AppConfigurationInFile `
            -ConfigPath $configPath `
            -Applications @([pscustomobject]@{ UniqueName = 'SalesApp'; MinimumVersion = '1.0' }) `
            -WhatIf | Should -BeFalse

        Get-Content -LiteralPath $configPath -Raw | Should -Be '@{}'
    }
}

Describe 'Dynamics 365 app drift and impact analysis' {
    It 'reports missing, below-minimum, and unassessed drift without treating unassessed as confirmed drift' {
        $apps = @(
            [pscustomobject]@{ UniqueName = 'Missing'; MinimumVersion = '1.0.0.0' }
            [pscustomobject]@{ UniqueName = 'Old'; MinimumVersion = '2.0.0.0' }
            [pscustomobject]@{ UniqueName = 'Unreadable'; MinimumVersion = '1.0.0.0' }
            [pscustomobject]@{ UniqueName = 'Invalid'; MinimumVersion = '1.0.0.0' }
        )
        $drift = Get-AnalysisD365AppDrift -Applications $apps -Installed @(
            [pscustomobject]@{ UniqueName = 'Old'; Version = '1.0.0.0' }
            [pscustomobject]@{ UniqueName = 'Unreadable'; Version = '' }
            [pscustomobject]@{ UniqueName = 'Invalid'; Version = 'bad' }
        )

        $drift.Status | Should -Be 'PartiallyAssessed'
        @($drift.Findings).Operation | Should -Contain 'Missing'
        @($drift.Findings).Operation | Should -Contain 'BelowMinimum'
        @($drift.Findings).Operation | Should -Not -Contain 'Unassessed'
        @($drift.Operations | Where-Object Operation -eq 'Unassessed').Count | Should -Be 2
        (Get-AnalysisD365AppDrift).Status | Should -Be 'NotConfigured'
        (Get-AnalysisD365AppDrift -Applications $apps -ReadFailure 'permission denied').Status |
            Should -Be 'PartiallyAssessed'
    }

    It 'reports proposed app upgrades and explicit unassessed API failures' {
        Mock Get-AlmD365AppEnvironmentContext { [pscustomobject]@{ EnvironmentId = 'target-id'; AccessToken = 'token' } }
        Mock Get-AlmD365AppPackageInventory {
            [pscustomobject]@{
                Installed = @([pscustomobject]@{ UniqueName = 'SalesApp'; Version = '1.0.0.0' })
                Available = @([pscustomobject]@{ UniqueName = 'SalesApp'; Version = '2.0.0.0' })
            }
        }
        $apps = @([pscustomobject]@{ UniqueName = 'SalesApp'; MinimumVersion = '2.0.0.0' })

        $analysis = Get-AnalysisD365AppsImpact `
            -CandidateApplications $apps `
            -BaselineApplications @([pscustomobject]@{ UniqueName = 'SalesApp'; MinimumVersion = '1.0.0.0' }) `
            -HasBaseline $true

        $analysis.Drift.Status | Should -Be 'Assessed'
        $analysis.DeploymentImpact.Operations[0].Operation | Should -Be 'Upgrade'
        $analysis.DeploymentImpact.Operations[0].AvailableVersion | Should -Be '2.0.0.0'

        Mock Get-AlmD365AppEnvironmentContext { throw 'permission denied' }
        $analysis = Get-AnalysisD365AppsImpact `
            -CandidateApplications $apps `
            -BaselineApplications @([pscustomobject]@{ UniqueName = 'SalesApp'; MinimumVersion = '1.0.0.0' }) `
            -HasBaseline $true
        $analysis.Drift.Status | Should -Be 'PartiallyAssessed'
        $analysis.Drift.Operations[0].Status | Should -Be 'Unassessed'
        $analysis.DeploymentImpact.Operations[0].Reason | Should -Match 'permission denied'
        $analysis = Get-AnalysisD365AppsImpact -HasBaseline $false
        $analysis.Drift.Status | Should -Be 'NotAssessed'
        $analysis.DeploymentImpact.Status | Should -Be 'NotConfigured'
    }

    It 'renders drift and deployment operations, including unassessed reasons' {
        $lines = [System.Collections.Generic.List[string]]::new()
        $report = [pscustomobject]@{
            Drift = [pscustomobject]@{
                D365Apps = [pscustomobject]@{
                    Status = 'PartiallyAssessed'
                    Reason = 'Read | permission denied'
                    Operations = @(
                        [pscustomobject]@{
                            UniqueName = 'SalesApp'
                            MinimumVersion = '2.0.0.0'
                            CurrentVersion = $null
                            Operation = 'Unassessed'
                            Reason = 'Read | permission denied'
                        }
                    )
                }
            }
            DeploymentImpact = [pscustomobject]@{
                D365Apps = [pscustomobject]@{
                    Status = 'PartiallyAssessed'
                    Operations = @(
                        [pscustomobject]@{
                            UniqueName = 'SalesApp'
                            MinimumVersion = '2.0.0.0'
                            CurrentVersion = $null
                            AvailableVersion = $null
                            Operation = 'Unassessed'
                            Reason = 'Read | permission denied'
                        }
                    )
                }
            }
        }

        Add-AnalysisD365AppsReportSection -Lines $lines -Report $report
        $markdown = $lines -join "`n"

        $markdown | Should -Match 'Drift assessment: \*\*Partially assessed\*\*'
        $markdown | Should -Match 'Details: Read \\\| permission denied'
        $markdown | Should -Match '\| SalesApp \| 2\.0\.0\.0 \| Not installed \| Unassessed \| Read \\\| permission denied \|'
        $markdown | Should -Match 'Deployment action'
        $markdown | Should -Match '\| SalesApp \| 2\.0\.0\.0 \| - \| - \| Not assessed \| Read \\\| permission denied \|'
    }
}

Describe 'Dynamics 365 app cloud endpoints' {
    It 'resolves the Power Platform API URL from the configured cloud and trims a trailing slash' {
        $savedCloud = $script:AlmCloudConfiguration
        try {
            $script:AlmCloudConfiguration = Get-AlmCloudConfiguration -Cloud 'usgov'
            Get-AlmD365AppApiUrl | Should -Be 'https://api.gov.powerplatform.microsoft.us'

            $script:AlmCloudConfiguration = [pscustomobject]@{ PowerPlatformApiUrl = 'https://api.example.test/' }
            Get-AlmD365AppApiUrl | Should -Be 'https://api.example.test'

            $script:AlmCloudConfiguration = $null
            Get-AlmD365AppApiUrl | Should -Be 'https://api.powerplatform.com'
        }
        finally {
            $script:AlmCloudConfiguration = $savedCloud
        }
    }

    It 'reads inventory and installs packages through the configured cloud host' {
        $savedCloud = $script:AlmCloudConfiguration
        $script:AlmCloudConfiguration = Get-AlmCloudConfiguration -Cloud 'usgov'
        try {
            Mock Invoke-RestMethod {
                if ($Method -eq 'Post') { return @{ lastOperation = @{ operationId = 'operation-id' } } }
                if ($Uri -like '*/operations/*') { return @{ status = 'Succeeded' } }
                return @{ value = @(@{ uniqueName = 'SalesApp'; version = '2.0.0.0'; state = 'Installed' }) }
            }
            Mock Start-Sleep {}

            $packages = @(Get-AlmD365AppPackageList -EnvironmentId 'environment-id' -State Installed -AccessToken 'token')
            $packages[0].UniqueName | Should -Be 'SalesApp'
            Should -Invoke Invoke-RestMethod -Times 1 -Exactly -ParameterFilter {
                $Uri -eq 'https://api.gov.powerplatform.microsoft.us/appmanagement/environments/environment-id/applicationPackages?appInstallState=Installed&api-version=2024-10-01'
            }

            $installed = Invoke-AlmD365AppPackageInstall `
                -EnvironmentId 'environment-id' `
                -UniqueName 'SalesApp' `
                -MinimumVersion '2.0.0.0' `
                -AccessToken 'token' `
                -TimeoutSeconds 10 `
                -PollIntervalSeconds 0

            $installed.Version | Should -Be '2.0.0.0'
            Should -Invoke Invoke-RestMethod -Times 1 -Exactly -ParameterFilter {
                $Method -eq 'Post' -and
                $Uri -eq 'https://api.gov.powerplatform.microsoft.us/appmanagement/environments/environment-id/applicationPackages/SalesApp/install?api-version=2024-10-01'
            }
            Should -Invoke Invoke-RestMethod -Times 1 -Exactly -ParameterFilter {
                $Uri -eq 'https://api.gov.powerplatform.microsoft.us/appmanagement/environments/environment-id/operations/operation-id?api-version=2024-10-01'
            }
        }
        finally {
            $script:AlmCloudConfiguration = $savedCloud
        }
    }
}
