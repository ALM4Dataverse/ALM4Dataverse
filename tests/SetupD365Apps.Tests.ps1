BeforeAll {
    $repoRoot = Split-Path $PSScriptRoot -Parent
    . (Join-Path $repoRoot 'pipelines/scripts/common.ps1')
    . (Join-Path $repoRoot 'setup/setup-common.ps1')

    function Get-DataverseConnection {
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'Url', Justification = 'The test stub fails closed and matches the Dataverse command signature.')]
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'AccessToken', Justification = 'The test stub fails closed and matches the Dataverse command signature.')]
        [CmdletBinding()]
        param($Url, $AccessToken)
        throw 'Unexpected live connection.'
    }

    function Get-DataverseWhoAmI {
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'Connection', Justification = 'The test stub fails closed and matches the Dataverse command signature.')]
        [CmdletBinding()]
        param($Connection)
        throw 'Unexpected live WhoAmI request.'
    }
}

Describe 'Dynamics 365 app setup configuration' {
    It 'validates supported numeric version shapes' {
        { Assert-SetupD365AppVersion -Version '1.2' } | Should -Not -Throw
        { Assert-SetupD365AppVersion -Version '1.2.3.4' } | Should -Not -Throw
        { Assert-SetupD365AppVersion -Version '1' } | Should -Throw '*two to four numeric parts*'
        { Assert-SetupD365AppVersion -Version '1.2.preview' } | Should -Throw '*two to four numeric parts*'
        { Assert-SetupD365AppVersion -Version '1.2.3.4.5' } | Should -Throw '*two to four numeric parts*'
    }

    It 'copies valid app entries and preserves unknown properties' {
        $configuration = @{
            d365Apps = @(
                [ordered]@{
                    uniqueName = 'msdyn_SalesApp'
                    futureProperty = 'keep this'
                }
                [ordered]@{
                    uniqueName = 'msdyn_CustomerService'
                    minimumVersion = '2.3.4.5'
                }
            )
        }

        $applications = @(Get-SetupD365AppConfiguration -Configuration $configuration)

        $applications.Count | Should -Be 2
        $applications[0].futureProperty | Should -Be 'keep this'
        $applications[1].minimumVersion | Should -Be '2.3.4.5'
        [object]::ReferenceEquals($applications[0], $configuration.d365Apps[0]) | Should -BeFalse
    }

    It 'rejects malformed or duplicate app entries' {
        { Get-SetupD365AppConfiguration -Configuration @{ d365Apps = 'msdyn_SalesApp' } } |
            Should -Throw '*array of hashtables*'
        { Get-SetupD365AppConfiguration -Configuration @{ d365Apps = @(@{ uniqueName = 'bad/name' }) } } |
            Should -Throw '*uniqueName*'
        {
            Get-SetupD365AppConfiguration -Configuration @{
                d365Apps = @(@{ uniqueName = 'SalesApp' }, @{ uniqueName = 'salesapp' })
            }
        } | Should -Throw '*duplicate package uniqueName*'
        {
            Get-SetupD365AppConfiguration -Configuration @{
                d365Apps = @(@{ uniqueName = 'SalesApp'; minimumVersion = 'latest' })
            }
        } | Should -Throw '*two to four numeric parts*'
    }

    It 'writes app settings only after an edit and supports clearing the list' {
        $existing = [ordered]@{ solutions = @(@{ name = 'contoso_core' }) }

        $unchanged = Get-SetupConfigurationWriteSetting -Settings $existing
        $unchanged.Contains('d365Apps') | Should -BeFalse

        $changed = Get-SetupConfigurationWriteSetting `
            -Settings $existing `
            -D365Apps @([ordered]@{ uniqueName = 'msdyn_SalesApp' }) `
            -PersistD365Apps
        $changed.solutions.Count | Should -Be 1
        $changed.d365Apps[0].uniqueName | Should -Be 'msdyn_SalesApp'

        $cleared = Get-SetupConfigurationWriteSetting -Settings $existing -PersistD365Apps
        @($cleared.d365Apps).Count | Should -Be 0
    }

    It 'resolves DEV environment URLs from direct and endpoint configuration' {
        Get-SetupD365AppEnvironmentUrl -BranchState @{
            DevEnvironmentConfiguration = @{ Url = 'https://contoso.crm.dynamics.com' }
        } | Should -Be 'https://contoso.crm.dynamics.com'
        Get-SetupD365AppEnvironmentUrl -BranchState @{
            DevEnvironmentConfiguration = @{ Endpoints = @{ WebApplication = 'https://contoso.crm.dynamics.com' } }
        } | Should -Be 'https://contoso.crm.dynamics.com'
        Get-SetupD365AppEnvironmentUrl -BranchState @{ BranchName = 'main' } | Should -BeNullOrEmpty
    }

    It 'uses the only configured DEV environment without prompting' {
        $branch = [pscustomobject]@{
            BranchName = 'main'
            DevEnvironmentConfiguration = @{ Url = 'https://contoso.crm.dynamics.com' }
        }

        $source = Get-SetupD365AppSourceBranch -BranchStates @($branch)

        $source.BranchName | Should -Be 'main'
        $source.EnvironmentUrl | Should -Be 'https://contoso.crm.dynamics.com'
    }

    It 'prompts for a DEV source branch when more than one is configured' {
        Mock Select-FromMenu { return 1 }
        $branchStates = @(
            [pscustomobject]@{ BranchName = 'main'; DevEnvironmentConfiguration = @{ Url = 'https://main.crm.dynamics.com' } }
            [pscustomobject]@{ BranchName = 'develop'; DevEnvironmentConfiguration = @{ Url = 'https://develop.crm.dynamics.com' } }
        )

        $source = Get-SetupD365AppSourceBranch -BranchStates $branchStates

        $source.BranchName | Should -Be 'develop'
        Should -Invoke Select-FromMenu -Times 1
    }

    It 'summarizes selected packages and minimum-version behavior' {
        $applications = @(
            [ordered]@{ uniqueName = 'SalesApp'; minimumVersion = '1.0.0.0' }
            [ordered]@{ uniqueName = 'CustomerService' }
        )

        Get-SetupD365AppConfigurationSummary -Applications $applications -SourceBranch 'main' |
            Should -Be 'main: SalesApp, CustomerService'
        $menuItems = @(Get-SetupD365AppMenuItem -Applications $applications)
        $menuItems[0].Label | Should -Be 'SalesApp - minimum 1.0.0.0'
        $menuItems[1].Label | Should -Be 'CustomerService - DEV version at EXPORT'
        $menuItems[-1].Target.Kind | Should -Be 'AddD365App'
        Get-SetupD365AppVersionForEntry -Application $applications[0] -Packages @(
            [pscustomobject]@{ UniqueName = 'SalesApp'; Version = '2.0.0.0' }
        ) | Should -Be '2.0.0.0'
        Get-SetupD365AppVersionForEntry -Application $applications[1] | Should -Be 'Not installed in selected DEV'
    }

    It 'reads and filters installed packages from the Power Platform API' {
        Mock Get-SetupAccessTokenCallback { return { param($resourceUrl) "example-token:$resourceUrl" } }
        Mock Invoke-WithSpectreStatus {
            param($Status, $ScriptBlock)
            Write-Verbose $Status
            & $ScriptBlock
        }
        Mock Get-DataverseConnection { return [pscustomobject]@{ OrganizationId = 'example-org-id' } }
        Mock Get-DataverseWhoAmI { return [pscustomobject]@{ OrganizationId = 'example-org-id' } }
        Mock Invoke-RestMethod {
            param($Uri, $Method, $Headers, $Body)
            if ($Method -ne 'Get' -or $Headers.Authorization -notlike 'Bearer example-token:*' -or
                -not [string]::IsNullOrWhiteSpace($Body)) {
                throw 'Unexpected Power Platform API request.'
            }
            if ($Uri -like '*environmentmanagement*') {
                return [pscustomobject]@{
                    value = @([pscustomobject]@{ id = 'example-env-id'; dataverseId = 'example-org-id' })
                }
            }
            return [pscustomobject]@{
                value = @(
                    [pscustomobject]@{ uniqueName = 'ZuluApp'; displayName = 'Zulu'; version = '2.0.0.0' }
                    [pscustomobject]@{ uniqueName = 'AlphaApp'; displayName = 'Alpha'; packageVersion = '1.0.0.0' }
                    [pscustomobject]@{ uniqueName = 'bad/name'; displayName = 'Unsupported'; version = '1.0' }
                    [pscustomobject]@{ displayName = 'Missing unique name'; version = '1.0' }
                )
            }
        }

        $inventory = Get-SetupD365AppInventory -EnvironmentUrl 'https://contoso.crm.dynamics.com'

        $inventory.EnvironmentId | Should -Be 'example-env-id'
        @($inventory.Packages).Count | Should -Be 2
        $inventory.Packages[0].UniqueName | Should -Be 'AlphaApp'
        $inventory.Packages[0].Version | Should -Be '1.0.0.0'
        Should -Invoke Invoke-RestMethod -Times 2
    }

    It 'adds one installed app through the guided editor and keeps it unpinned' {
        $script:setupD365MenuSelections = [System.Collections.Generic.Queue[int]]::new()
        $script:setupD365MenuSelections.Enqueue(0)
        $script:setupD365MenuSelections.Enqueue(1)
        $script:setupD365MenuSelections.Enqueue(3)
        Mock Select-FromMenu { return $script:setupD365MenuSelections.Dequeue() }
        Mock Get-SetupWebHost { return $null }
        Mock Get-SetupD365AppInventory {
            return [pscustomobject]@{
                EnvironmentId = 'example-env-id'
                Packages = @(
                    [pscustomobject]@{ UniqueName = 'SalesApp'; DisplayName = 'Sales Hub'; Version = '1.0.0.0' }
                    [pscustomobject]@{ UniqueName = 'FieldService'; DisplayName = 'Field Service'; Version = '2.0.0.0' }
                )
            }
        }
        $branch = [pscustomobject]@{
            BranchName = 'main'
            DevEnvironmentConfiguration = [pscustomobject]@{
                Url = 'https://contoso.crm.dynamics.com'
                FriendlyName = 'Contoso Development'
            }
        }

        $result = Invoke-SetupD365AppConfigurationEditor -BranchStates @($branch)

        $result.Changed | Should -BeTrue
        $result.SourceBranch | Should -Be 'main'
        $result.Applications.Count | Should -Be 1
        $result.Applications[0].uniqueName | Should -Be 'FieldService'
        $result.Applications[0].Contains('minimumVersion') | Should -BeFalse
    }

    It 'keeps existing apps editable and explains when app discovery has no DEV source' {
        Mock Select-FromMenu { return 3 }
        $application = [ordered]@{ uniqueName = 'SalesApp'; minimumVersion = '1.0.0.0' }

        $result = Invoke-SetupD365AppConfigurationEditor `
            -InitialApps @($application) `
            -BranchStates @() `
            -InitialAppName 'SalesApp'

        $result.Changed | Should -BeFalse
        $result.Applications.Count | Should -Be 1
        $result.Applications[0].minimumVersion | Should -Be '1.0.0.0'
        Should -Invoke Select-FromMenu -Times 1
    }

    It 'pins, unpins, removes, and leaves app entries unchanged through actions' {
        $applications = [System.Collections.Generic.List[object]]::new()
        $applications.Add([ordered]@{ uniqueName = 'SalesApp' })
        $script:setupD365MenuSelections = [System.Collections.Generic.Queue[int]]::new()
        $script:setupD365MenuSelections.Enqueue(0)
        $script:setupD365MenuSelections.Enqueue(1)
        $script:setupD365MenuSelections.Enqueue(3)
        $script:setupD365MenuSelections.Enqueue(2)
        Mock Select-FromMenu { return $script:setupD365MenuSelections.Dequeue() }
        Mock Read-TextWithDefault { return '2.0.0.0' }

        (Invoke-SetupD365AppEntryAction -Applications $applications -ApplicationIndex 0 -Packages @(
            [pscustomobject]@{ UniqueName = 'SalesApp'; Version = '1.0.0.0' }
        )) | Should -BeTrue
        $applications[0].minimumVersion | Should -Be '2.0.0.0'

        (Invoke-SetupD365AppEntryAction -Applications $applications -ApplicationIndex 0) | Should -BeTrue
        $applications[0].Contains('minimumVersion') | Should -BeFalse

        (Invoke-SetupD365AppEntryAction -Applications $applications -ApplicationIndex 0) | Should -BeFalse
        $applications.Count | Should -Be 1

        (Invoke-SetupD365AppEntryAction -Applications $applications -ApplicationIndex 0) | Should -BeTrue
        $applications.Count | Should -Be 0
    }
}
