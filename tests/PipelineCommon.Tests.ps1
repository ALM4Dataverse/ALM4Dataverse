BeforeAll {
    $repoRoot = Split-Path $PSScriptRoot -Parent
    . (Join-Path $repoRoot 'pipelines/scripts/common.ps1')
    function Invoke-TestPac {
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'Mock command signature; Pester inspects these arguments.')]
        param($Area, $Operation)
    }
    function Connect-PnPOnline {
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'Mock command signature; Pester inspects these arguments.')]
        [CmdletBinding()]
        param(
            [string]$Url,
            [string]$ClientId,
            [string]$Tenant,
            [switch]$FederatedIdentity,
            [switch]$AzureADWorkloadIdentity
        )
    }
    function Get-PnPSiteTemplate {
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'Mock command signature; Pester inspects these arguments.')]
        [CmdletBinding()]
        param(
            [string]$Out,
            [string[]]$Handlers,
            [switch]$Force
        )
    }
    function Invoke-PnPSiteTemplate {
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'Mock command signature; Pester inspects these arguments.')]
        [CmdletBinding()]
        param([string]$Path, [switch]$ClearSubScopes, [switch]$Handlers)
    }
}

Describe 'ALM configuration loading' {
    It 'rejects a missing configuration file' {
        { Get-AlmConfig -BaseDirectory $TestDrive } | Should -Throw '*alm-config.psd1 not found*'
    }

    It 'retains defaults while merging overrides and custom keys' {
        Set-Content -LiteralPath (Join-Path $TestDrive 'alm-config.psd1') -Value "@{ custom = 42; dynamicSetting = { param(`$Context) `$Context.HookType }; importTimeoutSeconds = 30; solutionCheck = @{ enabled = `$true } }"
        $config = Get-AlmConfig -BaseDirectory $TestDrive
        $config.custom | Should -Be 42
        $config.dynamicSetting | Should -BeOfType [scriptblock]
        $config.importTimeoutSeconds | Should -Be 30
        $config.solutionCheck.enabled | Should -BeTrue
        $config.solutionCheck.geo | Should -Be 'Europe'
        $config.buildVersion.default | Should -Be '1.0'
        $config.buildVersion.branches | Should -BeOfType [hashtable]
    }

    It 'keeps configuration diagnostics off by default and uses provider-native debug groups when enabled' {
        $savedEnvironment = @{
            GITHUB_ACTIONS = [Environment]::GetEnvironmentVariable('GITHUB_ACTIONS')
            TF_BUILD       = [Environment]::GetEnvironmentVariable('TF_BUILD')
        }
        try {
            Set-Content -LiteralPath (Join-Path $TestDrive 'alm-config.psd1') -Value "@{ custom = 'example' }"
            $script:configLogMessages = [System.Collections.Generic.List[string]]::new()
            Mock Write-Host { $script:configLogMessages.Add([string]$Object[0]) }

            [Environment]::SetEnvironmentVariable('GITHUB_ACTIONS', $null)
            [Environment]::SetEnvironmentVariable('TF_BUILD', $null)
            Get-AlmConfig -BaseDirectory $TestDrive | Out-Null
            $script:configLogMessages.Count | Should -Be 0

            [Environment]::SetEnvironmentVariable('GITHUB_ACTIONS', 'true')
            Get-AlmConfig -BaseDirectory $TestDrive -LogConfig $true | Out-Null
            $script:configLogMessages[0] | Should -Match '^::group::Loaded merged .*alm-config\.psd1$'
            @($script:configLogMessages | Where-Object { $_ -like '::debug::Loaded configuration: *' }).Count | Should -Be 1
            @($script:configLogMessages | Where-Object { $_ -eq '::endgroup::' }).Count | Should -Be 1

            $script:configLogMessages.Clear()
            [Environment]::SetEnvironmentVariable('GITHUB_ACTIONS', $null)
            [Environment]::SetEnvironmentVariable('TF_BUILD', 'True')
            Get-AlmConfig -BaseDirectory $TestDrive -LogConfig $true | Out-Null
            $script:configLogMessages[0] | Should -Match '^##\[group\] Loaded merged .*alm-config\.psd1$'
            @($script:configLogMessages | Where-Object {
                $_.StartsWith('##[debug]Loaded configuration: ', [StringComparison]::Ordinal)
            }).Count | Should -Be 1
            @($script:configLogMessages | Where-Object { $_ -eq '##[endgroup]' }).Count | Should -Be 1
        }
        finally {
            [Environment]::SetEnvironmentVariable('GITHUB_ACTIONS', $savedEnvironment.GITHUB_ACTIONS)
            [Environment]::SetEnvironmentVariable('TF_BUILD', $savedEnvironment.TF_BUILD)
        }
    }

    It 'pins Az.Accounts to a Dataverse-compatible version' {
        $defaults = Import-PowerShellDataFile (Join-Path $repoRoot 'alm-config-defaults.psd1')
        $defaults.scriptDependencies['Az.Accounts'] | Should -Be '5.5.5'
    }

    It 'configures the DotLiquid NuGet library for filtered placeholders' {
        $defaults = Import-PowerShellDataFile (Join-Path $repoRoot 'alm-config-defaults.psd1')
        $defaults.nugetDependencies['DotLiquid'] | Should -Be '2.3.260'
    }
}

Describe 'Dataverse requirement configuration' {
    It 'defaults requiresDataverse to true and validates the boolean' {
        Test-AlmRequiresDataverse -Config @{} | Should -BeTrue
        Test-AlmRequiresDataverse -Config @{ requiresDataverse = $null } | Should -BeTrue
        Test-AlmRequiresDataverse -Config @{ requiresDataverse = $true } | Should -BeTrue
        Test-AlmRequiresDataverse -Config @{ requiresDataverse = $false } | Should -BeFalse
        { Test-AlmRequiresDataverse -Config @{ requiresDataverse = 'false' } } | Should -Throw '*requiresDataverse must be $true or $false*'
    }

    It 'allows Dataverse-independent configuration when Dataverse is not required' {
        $config = @{
            requiresDataverse = $false
            dataverseDependentModules = @('solutions', 'd365Apps', 'data', 'organizationSettings')
            cmrApps           = @(@{ key = 'contacts' })
            solutions         = @()
            data              = @()
            hooks             = @{ postDeploy = @('hooks/lint.ps1', @{ path = 'hooks/dataverse.ps1'; skipWhenDataverseDisabled = $true }) }
            assets            = @('hooks')
            sharepointpnp     = @{ sets = @(@{ name = 'core'; path = 'sharepoint/core' }) }
            organizationSettings = @{}
            securityAssignments = @{
                securityRoles          = @()
                columnSecurityProfiles = @()
                teamMemberships        = @()
                excludeEnvironments    = @()
                maxParallel            = 1
            }
        }
        Assert-AlmDataverseIndependentConfiguration -Config $config -Operation 'BUILD' | Should -BeTrue

        Assert-AlmDataverseIndependentConfiguration -Config @{ requiresDataverse = $true; solutions = @(@{ name = 'Core' }) } -Operation 'BUILD' | Should -BeFalse
    }

    It 'treats configured securityAssignments values as Dataverse-dependent' {
        $normalized = @{
            requiresDataverse       = $false
            dataverseDependentModules = @('securityAssignments')
            securityAssignments     = @{
                securityRoles          = @()
                columnSecurityProfiles = @()
                teamMemberships        = @()
                excludeEnvironments    = @()
                maxParallel            = 1
            }
        }
        Assert-AlmDataverseIndependentConfiguration -Config $normalized -Operation 'BUILD' | Should -BeTrue

        foreach ($configured in @(
                @{ securityRoles = @(@{ mode = 'Add'; roles = @('System Administrator'); principal = @{ type = 'User'; name = 'user@example.com' } }) }
                @{ excludeEnvironments = @('DEV') }
                @{ customProperty = 'keep' }
            )) {
            $config = @{
                requiresDataverse         = $false
                dataverseDependentModules = @('securityAssignments')
                securityAssignments       = $configured
            }
            { Assert-AlmDataverseIndependentConfiguration -Config $config -Operation 'BUILD' } |
                Should -Throw '*securityAssignments*'
        }
    }

    It 'reads Dataverse-dependent modules from the shared defaults' {
        $defaults = Import-PowerShellDataFile (Join-Path $repoRoot 'alm-config-defaults.psd1')
        $modules = @(Get-AlmDataverseDependentModules -Config $defaults)
        $modules | Should -Contain 'solutions'
        $modules | Should -Contain 'modules'
        $modules | Should -Contain 'postDeployPowerPlatformSettings'
        $modules | Should -Not -Contain 'hooks'
        $modules | Should -Not -Contain 'sharepointpnp'
        $modules | Should -Not -Contain 'assets'
        $powerShellModules = @(Get-AlmDataverseDependentPowerShellModules -Config $defaults)
        $powerShellModules | Should -Contain 'Rnwood.Dataverse.Data.PowerShell'
        $powerShellModules | Should -Not -Contain 'Az.Accounts'
        { Get-AlmDataverseDependentModules -Config @{ dataverseDependentModules = 'solutions' } } | Should -Throw '*must be an array*'
        { Get-AlmDataverseDependentModules -Config @{ dataverseDependentModules = @('solutions', 'solutions') } } | Should -Throw '*more than once*'
        { Get-AlmDataverseDependentModules -Config @{} } | Should -Throw '*dataverseDependentModules is missing*'
        { Get-AlmDataverseDependentPowerShellModules -Config @{} } | Should -Throw '*dataverseDependentPowerShellModules is missing*'
    }

    It 'fails clearly when Dataverse-dependent settings or operations are used without Dataverse' {
        {
            Assert-AlmDataverseIndependentConfiguration -Config @{
                requiresDataverse = $false
                dataverseDependentModules = @('solutions', 'd365Apps', 'organizationSettings')
                solutions         = @(@{ name = 'Core' })
                d365Apps          = @(@{ uniqueName = 'msdyn_SalesApp' })
                organizationSettings = @{ isemailmonitoringallowed = $true }
            } -Operation 'EXPORT'
        } | Should -Throw 'requiresDataverse is `$false, so EXPORT supports only Dataverse-independent features*Remove or move these Dataverse-dependent settings*: solutions, d365Apps, organizationSettings*'

        {
            Assert-AlmRequiresDataverse -Config @{ requiresDataverse = $false } -Operation 'environment analysis'
        } | Should -Throw 'requiresDataverse is `$false, so environment analysis requires Dataverse and is not available*'

        { Assert-AlmRequiresDataverse -Config @{ requiresDataverse = $true } -Operation 'environment analysis' } | Should -Not -Throw
    }
}

Describe 'Connection reference resolution' {
    BeforeEach {
        $script:savedConnectionReferenceEnvironment = @{}
        foreach ($item in @(Get-Item Env:\* | Where-Object Name -Match '^(DataverseConnRef_|DATAVERSE_CONNECTION_REFS$|DATAVERSE_CONN_REFS$)')) {
            $script:savedConnectionReferenceEnvironment[$item.Name] = $item.Value
            Remove-Item -LiteralPath "Env:$($item.Name)" -ErrorAction SilentlyContinue
        }
    }

    AfterEach {
        foreach ($item in @(Get-Item Env:\* | Where-Object Name -Match '^(DataverseConnRef_|DATAVERSE_CONNECTION_REFS$|DATAVERSE_CONN_REFS$)')) {
            Remove-Item -LiteralPath "Env:$($item.Name)" -ErrorAction SilentlyContinue
        }
        foreach ($name in $script:savedConnectionReferenceEnvironment.Keys) {
            Set-Item -Path "Env:$name" -Value $script:savedConnectionReferenceEnvironment[$name]
        }
    }

    It 'applies prefixed variables and lets JSON values override matching names' {
        [Environment]::SetEnvironmentVariable('DataverseConnRef_contoso_prefixed', 'prefixed-only-id', 'Process')
        [Environment]::SetEnvironmentVariable('DataverseConnRef_contoso_conflict', 'prefixed-id', 'Process')
        $env:DATAVERSE_CONNECTION_REFS = '{"contoso_jsononly":"json-only-id","contoso_conflict":"json-winning-id"}'

        $references = Get-AlmConnectionReferenceMap

        $references['contoso_prefixed'] | Should -Be 'prefixed-only-id'
        $references['contoso_jsononly'] | Should -Be 'json-only-id'
        $references['contoso_conflict'] | Should -Be 'json-winning-id'
    }

    It 'uses DATAVERSE_CONN_REFS only when DATAVERSE_CONNECTION_REFS is blank' {
        $env:DATAVERSE_CONNECTION_REFS = ''
        $env:DATAVERSE_CONN_REFS = '{"contoso_legacy":"legacy-id"}'

        $references = Get-AlmConnectionReferenceMap
        $references['contoso_legacy'] | Should -Be 'legacy-id'

        $env:DATAVERSE_CONNECTION_REFS = '{"contoso_canonical":"canonical-id"}'
        $references = Get-AlmConnectionReferenceMap
        $references['contoso_canonical'] | Should -Be 'canonical-id'
        $references.ContainsKey('contoso_legacy') | Should -BeFalse
    }

    It 'rejects invalid JSON without including supplied values' {
        $env:DATAVERSE_CONNECTION_REFS = '{"contoso_connection":"private-json-value"'

        $message = $null
        try {
            $null = Get-AlmConnectionReferenceMap
        }
        catch {
            $message = $_.Exception.Message
        }
        $message | Should -Match 'DATAVERSE_CONNECTION_REFS is not valid JSON'
        $message | Should -Not -Match 'private-json-value'

        $env:DATAVERSE_CONNECTION_REFS = '["private-json-value"]'
        { Get-AlmConnectionReferenceMap } | Should -Throw '*must be a JSON object*'
    }
}

Describe 'SharePoint PnP federation' {
    BeforeAll {
        $script:pnpFederationEnvironmentNames = @(
            'ACTIONS_ID_TOKEN_REQUEST_URL'
            'ACTIONS_ID_TOKEN_REQUEST_TOKEN'
            'AZURE_CLIENT_ID'
            'AZURE_TENANT_ID'
            'AZURE_FEDERATED_TOKEN_FILE'
            'AZURE_AUTHORITY_HOST'
            'SYSTEM_OIDCREQUESTURI'
            'SYSTEM_ACCESSTOKEN'
            'AZURESUBSCRIPTION_SERVICE_CONNECTION_ID'
            'AZURESUBSCRIPTION_CLIENT_ID'
            'AZURESUBSCRIPTION_TENANT_ID'
        )
        $script:originalPnpFederationEnvironment = @{}
        foreach ($name in $script:pnpFederationEnvironmentNames) {
            $script:originalPnpFederationEnvironment[$name] = [Environment]::GetEnvironmentVariable($name)
        }
    }

    BeforeEach {
        $script:pnpModuleVersion = '3.4.0'
        foreach ($name in $script:pnpFederationEnvironmentNames) {
            [Environment]::SetEnvironmentVariable($name, $null)
        }
        Mock Get-Module { [pscustomobject]@{ Version = [version]$script:pnpModuleVersion } } -ParameterFilter {
            $Name -eq 'PnP.PowerShell'
        }
        Mock Connect-PnPOnline {}
    }

    AfterEach {
        foreach ($name in $script:pnpFederationEnvironmentNames) {
            [Environment]::SetEnvironmentVariable($name, $script:originalPnpFederationEnvironment[$name])
        }
    }

    It 'uses renewable provider-native federation in GitHub Actions' {
        [Environment]::SetEnvironmentVariable('ACTIONS_ID_TOKEN_REQUEST_URL', 'https://token.example.test')
        [Environment]::SetEnvironmentVariable('ACTIONS_ID_TOKEN_REQUEST_TOKEN', 'request-token')
        [Environment]::SetEnvironmentVariable('AZURE_CLIENT_ID', 'client-id')
        [Environment]::SetEnvironmentVariable('AZURE_TENANT_ID', 'tenant-id')

        Connect-AlmSharePointPnpSite -SiteUrl 'https://contoso.sharepoint.com/sites/core'

        Should -Invoke Connect-PnPOnline -Times 1 -Exactly -ParameterFilter {
            $Url -eq 'https://contoso.sharepoint.com/sites/core' -and
                $ClientId -eq 'client-id' -and
                $Tenant -eq 'tenant-id' -and
                $FederatedIdentity
        }
    }

    It 'uses provider-native federation in Azure DevOps service connection tasks' {
        [Environment]::SetEnvironmentVariable('SYSTEM_OIDCREQUESTURI', 'https://oidc.example.test')
        [Environment]::SetEnvironmentVariable('SYSTEM_ACCESSTOKEN', 'access-token')
        [Environment]::SetEnvironmentVariable('AZURESUBSCRIPTION_SERVICE_CONNECTION_ID', 'service-connection-id')
        [Environment]::SetEnvironmentVariable('AZURESUBSCRIPTION_CLIENT_ID', 'client-id')
        [Environment]::SetEnvironmentVariable('AZURESUBSCRIPTION_TENANT_ID', 'tenant-id')

        Connect-AlmSharePointPnpSite -SiteUrl 'https://contoso.sharepoint.com/sites/core'

        Should -Invoke Connect-PnPOnline -Times 1 -Exactly -ParameterFilter {
            $ClientId -eq 'client-id' -and $Tenant -eq 'tenant-id' -and $FederatedIdentity
        }
    }

    It 'requires an authority host for a workload identity token file' {
        $tokenPath = Join-Path $TestDrive 'federated-token'
        Set-Content -LiteralPath $tokenPath -Value 'token'
        [Environment]::SetEnvironmentVariable('AZURE_FEDERATED_TOKEN_FILE', $tokenPath)
        [Environment]::SetEnvironmentVariable('AZURE_CLIENT_ID', 'client-id')
        [Environment]::SetEnvironmentVariable('AZURE_TENANT_ID', 'tenant-id')

        { Connect-AlmSharePointPnpSite -SiteUrl 'https://contoso.sharepoint.com/sites/core' } |
            Should -Throw '*AZURE_AUTHORITY_HOST*'
        Should -Invoke Connect-PnPOnline -Times 0 -Exactly
    }

    It 'uses the workload identity token file when no provider-native context is present' {
        $tokenPath = Join-Path $TestDrive 'federated-token'
        Set-Content -LiteralPath $tokenPath -Value 'token'
        [Environment]::SetEnvironmentVariable('AZURE_FEDERATED_TOKEN_FILE', $tokenPath)
        [Environment]::SetEnvironmentVariable('AZURE_AUTHORITY_HOST', 'https://login.microsoftonline.com/')
        [Environment]::SetEnvironmentVariable('AZURE_CLIENT_ID', 'client-id')
        [Environment]::SetEnvironmentVariable('AZURE_TENANT_ID', 'tenant-id')

        Connect-AlmSharePointPnpSite -SiteUrl 'https://contoso.sharepoint.com/sites/core'

        Should -Invoke Connect-PnPOnline -Times 1 -Exactly -ParameterFilter {
            $Url -eq 'https://contoso.sharepoint.com/sites/core' -and $AzureADWorkloadIdentity
        }
    }

    It 'requires PnP.PowerShell 3.4.0 or later' {
        $script:pnpModuleVersion = '3.3.0'

        { Assert-AlmSharePointPnpPrerequisite } |
            Should -Throw '*version 3.4.0 or later is required*'
    }

    It 'requires the PnP commands used by deployment and export' {
        Mock Get-Command {
            if ($Name -eq $script:missingPnpCommand) { return $null }
            return [pscustomobject]@{ Parameters = @{} }
        } -ParameterFilter {
            $Name -in @('Connect-PnPOnline', 'Invoke-PnPSiteTemplate', 'Get-PnPSiteTemplate')
        }

        foreach ($script:missingPnpCommand in @('Connect-PnPOnline', 'Invoke-PnPSiteTemplate', 'Get-PnPSiteTemplate')) {
            { Assert-AlmSharePointPnpPrerequisite -ForExport } |
                Should -Throw "*command '$script:missingPnpCommand' is unavailable*"
        }
    }
}

Describe 'SharePoint PnP export path safety' {
    It 'requires each configured template set to contain a top-level XML file' {
        $sourceDirectory = Join-Path $TestDrive 'missing-template-repository'
        $setPath = Join-Path $sourceDirectory 'sharepoint/core'
        New-Item -ItemType Directory -Path $setPath -Force | Out-Null
        $config = @{
            sharepointpnp = @{
                sets = @(@{ name = 'renamed-core'; path = 'sharepoint/core' })
            }
        }

        {
            Get-AlmSharePointPnpConfiguration -Config $config -BaseDirectory $sourceDirectory -RequirePaths -RequireTemplates
        } | Should -Throw "*SharePoint PnP set 'renamed-core' contains no top-level XML template files*"

        Set-Content -LiteralPath (Join-Path $setPath 'core.xml') -Value '<pnp:ProvisioningTemplate />'
        $sets = @(Get-AlmSharePointPnpConfiguration -Config $config -BaseDirectory $sourceDirectory -RequirePaths -RequireTemplates)
        $sets | Should -HaveCount 1
    }

    It 'rejects colliding export paths but allows a non-exporting set to share one' {
        $config = @{
            sharepointpnp = @{
                sets = @(
                    @{ name = 'first'; path = 'sharepoint/core'; export = $true }
                    @{ name = 'second'; path = 'sharepoint/./core/'; export = $true }
                )
            }
        }

        {
            Get-AlmSharePointPnpConfiguration -Config $config -BaseDirectory $TestDrive
        } | Should -Throw '*export-enabled sets must use unique paths*'

        $config.sharepointpnp.sets[1].export = $false
        $sets = @(Get-AlmSharePointPnpConfiguration -Config $config -BaseDirectory $TestDrive)
        $sets | Should -HaveCount 2
    }

    It 'validates every PnP set before connecting to any target site' {
        $artifactDirectory = Join-Path $TestDrive 'deploy-pnp-artifacts'
        $firstSetPath = Join-Path $artifactDirectory 'sharepoint/first'
        $emptySetPath = Join-Path $artifactDirectory 'sharepoint/empty'
        New-Item -ItemType Directory -Path $firstSetPath, $emptySetPath -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $firstSetPath 'first.xml') -Value '<pnp:ProvisioningTemplate />'
        Mock Connect-AlmSharePointPnpSite {}

        $sets = @(
            [pscustomobject]@{ Name = 'first'; Path = 'sharepoint/first'; SiteUrl = 'https://contoso.sharepoint.com/sites/first' }
            [pscustomobject]@{ Name = 'empty'; Path = 'sharepoint/empty'; SiteUrl = 'https://contoso.sharepoint.com/sites/empty' }
        )

        { Invoke-AlmSharePointPnpDeploy -Sets $sets -BaseDirectory $artifactDirectory } |
            Should -Throw "*SharePoint PnP template set 'empty' contains no XML template files*"
        Should -Invoke Connect-AlmSharePointPnpSite -Times 0 -Exactly
    }

    It 'switches sites and applies each set in filename order' {
        $artifactDirectory = Join-Path $TestDrive 'deploy-pnp-order-artifacts'
        $firstSetPath = Join-Path $artifactDirectory 'sharepoint/first'
        $secondSetPath = Join-Path $artifactDirectory 'sharepoint/second'
        New-Item -ItemType Directory -Path $firstSetPath, $secondSetPath -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $firstSetPath 'z-last.xml') -Value '<pnp:ProvisioningTemplate />'
        Set-Content -LiteralPath (Join-Path $firstSetPath 'a-first.xml') -Value '<pnp:ProvisioningTemplate />'
        Set-Content -LiteralPath (Join-Path $secondSetPath 'b-second.xml') -Value '<pnp:ProvisioningTemplate />'
        Set-Content -LiteralPath (Join-Path $secondSetPath 'a-first.xml') -Value '<pnp:ProvisioningTemplate />'
        $script:pnpDeploymentEvents = [System.Collections.Generic.List[string]]::new()
        Mock Connect-AlmSharePointPnpSite {
            $script:pnpDeploymentEvents.Add("connect:$SiteUrl")
        }
        Mock Invoke-PnPSiteTemplate {
            $script:pnpDeploymentEvents.Add("template:$([System.IO.Path]::GetFileName($Path))")
        }

        $sets = @(
            [pscustomobject]@{ Name = 'first'; Path = 'sharepoint/first'; SiteUrl = 'https://contoso.sharepoint.com/sites/first' }
            [pscustomobject]@{ Name = 'second'; Path = 'sharepoint/second'; SiteUrl = 'https://contoso.sharepoint.com/sites/second' }
        )

        Invoke-AlmSharePointPnpDeploy -Sets $sets -BaseDirectory $artifactDirectory

        $script:pnpDeploymentEvents | Should -Be @(
            'connect:https://contoso.sharepoint.com/sites/first'
            'template:a-first.xml'
            'template:z-last.xml'
            'connect:https://contoso.sharepoint.com/sites/second'
            'template:a-first.xml'
            'template:b-second.xml'
        )
    }

    It 'rejects linked template paths before connecting or exporting' {
        $sourceDirectory = Join-Path $TestDrive 'repository'
        New-Item -ItemType Directory -Path $sourceDirectory | Out-Null
        Mock Assert-CodeAppPathHasNoReparsePoint { throw 'linked path rejected' }
        Mock Connect-AlmSharePointPnpSite {}

        $sets = @([pscustomobject]@{
            Name = 'core'
            Path = 'sharepoint/core/'
            SiteUrlEnvironmentVariable = 'SHAREPOINT_SITE_URL'
            Export = $true
        })

        { Invoke-AlmSharePointPnpExport -Sets $sets -SourceDirectory $sourceDirectory } |
            Should -Throw '*linked path rejected*'

        Should -Invoke Assert-CodeAppPathHasNoReparsePoint -Times 1 -Exactly -ParameterFilter {
            $BaseDirectory -eq $sourceDirectory -and
                $Path -eq [System.IO.Path]::GetFullPath((Join-Path $sourceDirectory 'sharepoint/core')) -and
                $PathLabel -eq "SharePoint PnP set 'core' path"
        }
        Should -Invoke Connect-AlmSharePointPnpSite -Times 0 -Exactly
    }

    It 'checks the XML output path before exporting' {
        $sourceDirectory = Join-Path $TestDrive 'output-path-repository'
        New-Item -ItemType Directory -Path $sourceDirectory | Out-Null
        $expectedOutputPath = Join-Path $sourceDirectory 'sharepoint/core/core.xml'
        $previousSiteUrl = [Environment]::GetEnvironmentVariable('SHAREPOINT_SITE_URL')
        [Environment]::SetEnvironmentVariable('SHAREPOINT_SITE_URL', 'https://contoso.sharepoint.com/sites/core')
        Mock Assert-CodeAppPathHasNoReparsePoint { $Path }
        Mock Connect-AlmSharePointPnpSite {}
        Mock Get-PnPSiteTemplate {}

        $sets = @([pscustomobject]@{
            Name = 'renamed-core'
            Path = 'sharepoint/core'
            SiteUrlEnvironmentVariable = 'SHAREPOINT_SITE_URL'
            Export = $true
        })

        try {
            Invoke-AlmSharePointPnpExport -Sets $sets -SourceDirectory $sourceDirectory
        }
        finally {
            [Environment]::SetEnvironmentVariable('SHAREPOINT_SITE_URL', $previousSiteUrl)
        }

        Should -Invoke Assert-CodeAppPathHasNoReparsePoint -Times 3 -Exactly
        Should -Invoke Assert-CodeAppPathHasNoReparsePoint -Times 1 -Exactly -ParameterFilter {
            $Path -eq $expectedOutputPath -and
                $PathLabel -eq "SharePoint PnP set 'renamed-core' output path"
        }
        Should -Invoke Get-PnPSiteTemplate -Times 1 -Exactly -ParameterFilter {
            $Out -eq $expectedOutputPath -and $Force
        }
    }
}

Describe 'Branch BUILD validation settings' {
    It 'resolves per-branch environments and inherits or overrides the legacy baseline' {
        $config = @{
            buildValidation = @{ baselineRelease = '@GLOBAL' }
            branches = @{
                main = @{ buildValidation = @{ environmentName = ' Build-main '; baselineRelease = '@TEST' } }
                develop = @{ buildValidation = @{ environmentName = 'Build-develop' } }
            }
        }

        $main = Get-AlmBuildValidationConfiguration -Config $config -BranchName 'MAIN'
        $main.Enabled | Should -BeTrue
        $main.EnvironmentName | Should -Be Build-main
        $main.BaselineRelease | Should -Be '@TEST'

        $develop = Get-AlmBuildValidationConfiguration -Config $config -BranchName develop
        $develop.Enabled | Should -BeTrue
        $develop.EnvironmentName | Should -Be Build-develop
        $develop.BaselineRelease | Should -Be '@GLOBAL'
    }

    It 'matches Azure DevOps refs/heads values against configured branch names' {
        $config = @{
            branches = @{
                'release/1.x' = @{ buildValidation = @{ environmentName = 'Build-release'; baselineRelease = '@RELEASE' } }
            }
        }

        $validation = Get-AlmBuildValidationConfiguration -Config $config -BranchName 'refs/heads/release/1.x'
        $validation.Enabled | Should -BeTrue
        $validation.EnvironmentName | Should -Be 'Build-release'
        $validation.BaselineRelease | Should -Be '@RELEASE'
    }

    It 'treats an explicit empty baseline as an override and keeps unconfigured branches disabled' {
        $config = @{
            buildValidation = @{ baselineRelease = '@GLOBAL' }
            branches = @{ main = @{ buildValidation = @{ environmentName = ''; baselineRelease = '' } } }
        }

        $main = Get-AlmBuildValidationConfiguration -Config $config -BranchName main
        $main.Enabled | Should -BeFalse
        $main.BaselineRelease | Should -Be ''

        $other = Get-AlmBuildValidationConfiguration -Config $config -BranchName feature
        $other.Enabled | Should -BeFalse
        $other.BaselineRelease | Should -Be '@GLOBAL'
    }

    It 'rejects malformed branch validation shapes' {
        { Get-AlmBuildValidationConfiguration -Config @{ branches = @('main') } -BranchName main } |
            Should -Throw '*branches setting must be a hashtable*'
        { Get-AlmBuildValidationConfiguration -Config @{ branches = @{ main = 'invalid' } } -BranchName main } |
            Should -Throw '*Configuration for branch*must be a hashtable*'
        { Get-AlmBuildValidationConfiguration -Config @{ branches = @{ main = @{ buildValidation = 'invalid' } } } -BranchName main } |
            Should -Throw '*BUILD validation configuration*must be a hashtable*'
    }
}

Describe 'Configured setting maps' {
    BeforeAll {
        $script:savedNuGetCache = $env:ALM4DATAVERSE_NUGET_CACHE
        # Load from the real user cache, not $TestDrive: Windows locks a loaded
        # assembly, so Pester cannot delete the test drive when the DLL lives there.
        $env:ALM4DATAVERSE_NUGET_CACHE = Join-Path (Join-Path $HOME '.alm4dataverse/tools') 'nuget'
        if (-not ('DotLiquid.Template' -as [type])) {
            Install-AlmNuGetDependency -PackageId 'DotLiquid' -Version '2.3.260' | Out-Null
        }
    }

    AfterAll {
        $env:ALM4DATAVERSE_NUGET_CACHE = $script:savedNuGetCache
    }

    It 'expands placeholders embedded in values and accepts an existing empty variable' {
        $saved = $env:ALM_SETTING_SUFFIX
        $env:ALM_SETTING_SUFFIX = ''
        try {
            $resolved = Resolve-ConfiguredSettingMap -Settings @{
                Value = 'prefix-$(ALM_SETTING_SUFFIX)-$(ALM_SETTING_SUFFIX)'
            } -SettingMapName 'organizationSettings' -Context @{}
            $resolved.Value | Should -Be 'prefix--'
        }
        finally {
            $env:ALM_SETTING_SUFFIX = $saved
        }
    }

    It 'rejects a missing placeholder variable with setting context' {
        $missingName = 'ALM_MISSING_SETTING_' + [guid]::NewGuid().ToString('N')
        {
            Resolve-ConfiguredSettingMap -Settings @{ Value = '$(' + $missingName + ')' } -SettingMapName 'powerPlatformSettings' -Context @{}
        } | Should -Throw "*$missingName*powerPlatformSettings*"
    }

    It 'applies Liquid filters and filter chains' {
        $savedValue = $env:ALM_SETTING_LIQUID_VALUE
        $savedSuffix = $env:ALM_SETTING_LIQUID_SUFFIX
        $env:ALM_SETTING_LIQUID_VALUE = ' a b&c '
        $env:ALM_SETTING_LIQUID_SUFFIX = '!'
        try {
            $resolved = Resolve-ConfiguredSettingMap -Settings @{
                Encoded = '$(ALM_SETTING_LIQUID_VALUE | url_encode)'
                Chained = '$(ALM_SETTING_LIQUID_VALUE | strip | upcase | append: env.ALM_SETTING_LIQUID_SUFFIX)'
            } -SettingMapName 'organizationSettings' -Context @{ Config = @{ nugetDependencies = @{ DotLiquid = '2.3.260' } } }

            $resolved.Encoded | Should -Be '+a+b%26c+'
            $resolved.Chained | Should -Be 'A B&C!'
        }
        finally {
            $env:ALM_SETTING_LIQUID_VALUE = $savedValue
            $env:ALM_SETTING_LIQUID_SUFFIX = $savedSuffix
        }
    }

    It 'expands nested placeholders in filter arguments' {
        $savedValue = $env:ALM_SETTING_LIQUID_VALUE
        $savedSearch = $env:ALM_SETTING_LIQUID_SEARCH
        $savedReplacement = $env:ALM_SETTING_LIQUID_REPLACE
        $env:ALM_SETTING_LIQUID_VALUE = 'one-two'
        $env:ALM_SETTING_LIQUID_SEARCH = '-'
        $env:ALM_SETTING_LIQUID_REPLACE = '_'
        try {
            $resolved = Resolve-ConfiguredSettingMap -Settings @{
                Value = '$(ALM_SETTING_LIQUID_VALUE | replace: ''$(ALM_SETTING_LIQUID_SEARCH)'', ''$(ALM_SETTING_LIQUID_REPLACE)'')'
            } -SettingMapName 'organizationSettings' -Context @{}

            $resolved.Value | Should -Be 'one_two'
        }
        finally {
            $env:ALM_SETTING_LIQUID_VALUE = $savedValue
            $env:ALM_SETTING_LIQUID_SEARCH = $savedSearch
            $env:ALM_SETTING_LIQUID_REPLACE = $savedReplacement
        }
    }

    It 'allows a missing filtered variable only when default is used' {
        $missingName = 'ALM_MISSING_LIQUID_' + [guid]::NewGuid().ToString('N')
        try {
            $resolved = Resolve-ConfiguredSettingMap -Settings @{
                Value = '$(' + $missingName + " | default: 'fallback')"
            } -SettingMapName 'organizationSettings' -Context @{}
            $resolved.Value | Should -Be 'fallback'

            {
                Resolve-ConfiguredSettingMap -Settings @{ Value = '$(' + $missingName + ' | upcase)' } -SettingMapName 'organizationSettings' -Context @{}
            } | Should -Throw "*$missingName*organizationSettings*"
        }
        finally {
            [Environment]::SetEnvironmentVariable($missingName, $null)
        }
    }

    It 'keeps inserted values literal instead of expanding or rendering them again' {
        $savedValue = $env:ALM_SETTING_LIQUID_VALUE
        $savedNested = $env:ALM_SETTING_LIQUID_NESTED
        $env:ALM_SETTING_LIQUID_VALUE = '$(ALM_SETTING_LIQUID_NESTED) {{ other }}'
        $env:ALM_SETTING_LIQUID_NESTED = 'nested-value'
        try {
            $resolved = Resolve-ConfiguredSettingMap -Settings @{
                Plain = '$(ALM_SETTING_LIQUID_VALUE)'
                Filtered = '$(ALM_SETTING_LIQUID_VALUE | append: ''!'')'
            } -SettingMapName 'organizationSettings' -Context @{}

            $resolved.Plain | Should -Be '$(ALM_SETTING_LIQUID_NESTED) {{ other }}'
            $resolved.Filtered | Should -Be '$(ALM_SETTING_LIQUID_NESTED) {{ other }}!'
        }
        finally {
            $env:ALM_SETTING_LIQUID_VALUE = $savedValue
            $env:ALM_SETTING_LIQUID_NESTED = $savedNested
        }
    }

    It 'keeps resembling text literal and supports quoted parentheses in filters' {
        $savedValue = $env:ALM_SETTING_LIQUID_VALUE
        $env:ALM_SETTING_LIQUID_VALUE = 'a)b'
        try {
            $resolved = Resolve-ConfiguredSettingMap -Settings @{
                Literal = '$(ALM_SETTING_LIQUID_VALUE extra)'
                Quoted = '$(ALM_SETTING_LIQUID_VALUE | append: '')'')'
            } -SettingMapName 'organizationSettings' -Context @{}

            $resolved.Literal | Should -Be '$(ALM_SETTING_LIQUID_VALUE extra)'
            $resolved.Quoted | Should -Be 'a)b)'
        }
        finally {
            $env:ALM_SETTING_LIQUID_VALUE = $savedValue
        }
    }

    It 'reports malformed Liquid with the setting context' {
        $savedValue = $env:ALM_SETTING_LIQUID_VALUE
        $env:ALM_SETTING_LIQUID_VALUE = 'value'
        try {
            {
                Resolve-ConfiguredSettingMap -Settings @{ Value = '$(ALM_SETTING_LIQUID_VALUE | )' } -SettingMapName 'organizationSettings' -Context @{}
            } | Should -Throw '*Liquid*organizationSettings*'

            {
                Resolve-ConfiguredSettingMap -Settings @{ Value = '$(ALM_SETTING_LIQUID_VALUE | no_such_filter)' } -SettingMapName 'organizationSettings' -Context @{}
            } | Should -Throw '*unsupported filter*no_such_filter*'
        }
        finally {
            $env:ALM_SETTING_LIQUID_VALUE = $savedValue
        }
    }

    It 'downloads and caches a configured NuGet library' {
        $cacheRoot = Join-Path $TestDrive 'nuget-install-cache'
        $savedCache = $env:ALM4DATAVERSE_NUGET_CACHE
        $env:ALM4DATAVERSE_NUGET_CACHE = $cacheRoot
        try {
            $path = Install-AlmNuGetDependency -PackageId 'DotLiquid' -Version '2.3.260'
            $path | Should -Exist
            $path | Should -BeLike "$cacheRoot*"
            (Get-Item -LiteralPath $path).Length | Should -BeGreaterThan 0

            $cachedPath = Install-AlmNuGetDependency -PackageId 'DotLiquid' -Version '2.3.260'
            $cachedPath | Should -Be $path
        }
        finally {
            $env:ALM4DATAVERSE_NUGET_CACHE = $savedCache
        }
    }

    It 'rejects unsafe NuGet package identifiers and floating versions' {
        { Install-AlmNuGetDependency -PackageId '../DotLiquid' -Version '2.3.260' } | Should -Throw '*invalid*'
        { Install-AlmNuGetDependency -PackageId 'DotLiquid' -Version 'latest' } | Should -Throw '*invalid*'
    }

    It 'installs every configured NuGet dependency' {
        $savedCache = $env:ALM4DATAVERSE_NUGET_CACHE
        $env:ALM4DATAVERSE_NUGET_CACHE = Join-Path $TestDrive 'nuget-cache'
        try {
            { Install-AlmConfiguredNuGetDependency -Config @{ nugetDependencies = @{ DotLiquid = '2.3.260' } } } | Should -Not -Throw
            { Install-AlmConfiguredNuGetDependency -Config @{} } | Should -Not -Throw
            { Install-AlmConfiguredNuGetDependency -Config @{ nugetDependencies = @{ DotLiquid = '' } } } | Should -Throw '*exact version*'
            { Install-AlmConfiguredNuGetDependency -Config @{ nugetDependencies = 'invalid' } } | Should -Throw '*hashtable*'
        }
        finally {
            $env:ALM4DATAVERSE_NUGET_CACHE = $savedCache
        }
    }

    It 'uses the configured DotLiquid version and falls back to the default' {
        $config = @{ nugetDependencies = @{ DotLiquid = '9.9.9' } }
        Get-AlmNuGetDependencyVersion -Config $config -PackageId 'DotLiquid' -DefaultVersion '2.3.260' | Should -Be '9.9.9'
        Get-AlmNuGetDependencyVersion -Config @{} -PackageId 'DotLiquid' -DefaultVersion '2.3.260' | Should -Be '2.3.260'
    }

    It 'identifies the source map when a scriptblock emits an invalid number of values' {
        $settings = @{
            ComputedValue = { 'first'; 'second' }
        }

        {
            Resolve-ConfiguredSettingMap -Settings $settings -SettingMapName 'powerPlatformSettings' -Context @{}
        } | Should -Throw '*powerPlatformSettings*'
    }

    It 'uses DefaultAzureCredential when a client secret is not configured' {
        $savedClientId = $env:AZURE_CLIENT_ID
        $savedTenantId = $env:AZURE_TENANT_ID
        $savedClientSecret = $env:AZURE_CLIENT_SECRET
        $env:AZURE_CLIENT_ID = 'federated-client'
        $env:AZURE_TENANT_ID = 'federated-tenant'
        $env:AZURE_CLIENT_SECRET = $null
        Mock Get-DefaultAzureCredentialAccessToken { 'default-credential-token' }

        try {
            Get-PowerPlatformApiAccessToken | Should -Be 'default-credential-token'
            Should -Invoke Get-DefaultAzureCredentialAccessToken -Times 1 -Exactly
        }
        finally {
            $env:AZURE_CLIENT_ID = $savedClientId
            $env:AZURE_TENANT_ID = $savedTenantId
            $env:AZURE_CLIENT_SECRET = $savedClientSecret
        }
    }
}

Describe 'Power Platform environment resolution' {
    It 'requests the Power Platform and admin API scopes from the configured identity' {
        $savedClientSecret = $env:AZURE_CLIENT_SECRET
        $env:AZURE_CLIENT_SECRET = $null
        Mock Get-DefaultAzureCredentialAccessToken { 'identity-token' }
        try {
            Get-PowerPlatformApiAccessToken | Should -Be 'identity-token'
            Should -Invoke Get-DefaultAzureCredentialAccessToken -Times 1 -Exactly -ParameterFilter {
                $Scope -eq 'https://api.powerplatform.com/.default'
            }

            Get-BapApiAccessToken | Should -Be 'identity-token'
            Should -Invoke Get-DefaultAzureCredentialAccessToken -Times 1 -Exactly -ParameterFilter {
                $Scope -eq 'https://api.bap.microsoft.com/.default'
            }
        }
        finally {
            $env:AZURE_CLIENT_SECRET = $savedClientSecret
        }
    }

    It 'retries a transient client-secret token request with an explicit timeout' {
        $savedClientId = $env:AZURE_CLIENT_ID
        $savedTenantId = $env:AZURE_TENANT_ID
        $savedClientSecret = $env:AZURE_CLIENT_SECRET
        $savedAuthorityHost = $env:AZURE_AUTHORITY_HOST
        $savedCloud = $script:AlmCloudConfiguration
        $env:AZURE_CLIENT_ID = 'example-client'
        $env:AZURE_TENANT_ID = 'example-tenant'
        $env:AZURE_CLIENT_SECRET = 'example-secret'
        $env:AZURE_AUTHORITY_HOST = 'https://login.example.test'
        $script:AlmCloudConfiguration = $null
        $script:tokenAttempts = 0
        Mock Invoke-RestMethod {
            $script:tokenAttempts++
            if ($script:tokenAttempts -lt 3) { throw 'token endpoint temporarily unavailable' }
            [pscustomobject]@{ access_token = 'retried-token' }
        }
        Mock Start-Sleep {}

        try {
            Get-PowerPlatformApiAccessToken | Should -Be 'retried-token'
            $script:tokenAttempts | Should -Be 3
            Should -Invoke Invoke-RestMethod -Times 3 -Exactly -ParameterFilter {
                $Method -eq 'Post' -and $TimeoutSec -eq 30 -and $Uri -like 'https://login.example.test/example-tenant/oauth2/v2.0/token'
            }
            Should -Invoke Start-Sleep -Times 2 -Exactly
        }
        finally {
            foreach ($entry in @(
                    @('AZURE_CLIENT_ID', $savedClientId),
                    @('AZURE_TENANT_ID', $savedTenantId),
                    @('AZURE_CLIENT_SECRET', $savedClientSecret),
                    @('AZURE_AUTHORITY_HOST', $savedAuthorityHost))) {
                if ($null -eq $entry[1]) { Remove-Item -LiteralPath "Env:$($entry[0])" -ErrorAction SilentlyContinue }
                else { [Environment]::SetEnvironmentVariable($entry[0], $entry[1]) }
            }
            $script:AlmCloudConfiguration = $savedCloud
        }
    }

    It 'uses the configured cloud for API scopes and admin endpoints' {
        $savedCloud = $script:AlmCloudConfiguration
        $script:AlmCloudConfiguration = Get-AlmCloudConfiguration -Cloud 'usgov'
        $savedClientSecret = $env:AZURE_CLIENT_SECRET
        $env:AZURE_CLIENT_SECRET = $null
        Mock Get-DefaultAzureCredentialAccessToken { 'identity-token' }
        Mock Invoke-RestMethod {
            [pscustomobject]@{
                value = @(
                    [pscustomobject]@{
                        name = 'environment-1'
                        properties = [pscustomobject]@{
                            linkedEnvironmentMetadata = [pscustomobject]@{
                                resourceId = 'organization-1'
                                instanceUrl = 'https://org1.crm9.dynamics.com/'
                            }
                        }
                    }
                )
            }
        }
        try {
            Get-PowerPlatformApiAccessToken | Should -Be 'identity-token'
            Should -Invoke Get-DefaultAzureCredentialAccessToken -Times 1 -Exactly -ParameterFilter {
                $Scope -eq 'https://api.gov.powerplatform.microsoft.us/.default'
            }

            Get-BapApiAccessToken | Should -Be 'identity-token'
            Should -Invoke Get-DefaultAzureCredentialAccessToken -Times 1 -Exactly -ParameterFilter {
                $Scope -eq 'https://gov.api.bap.microsoft.us/.default'
            }

            Resolve-PowerPlatformEnvironmentIdFromBap -OrganizationId 'organization-1' -AccessToken 'token' |
                Should -Be 'environment-1'
            Should -Invoke Invoke-RestMethod -Times 1 -Exactly -ParameterFilter {
                $Uri -eq 'https://gov.api.bap.microsoft.us/providers/Microsoft.BusinessAppPlatform/scopes/admin/environments?api-version=2020-10-01'
            }
        }
        finally {
            $script:AlmCloudConfiguration = $savedCloud
            $env:AZURE_CLIENT_SECRET = $savedClientSecret
        }
    }

    It 'matches an admin API environment by Dataverse organization ID' {
        Mock Invoke-RestMethod {
            [pscustomobject]@{
                value = @(
                    [pscustomobject]@{
                        name = 'environment-1'
                        properties = [pscustomobject]@{
                            linkedEnvironmentMetadata = [pscustomobject]@{
                                resourceId = 'organization-1'
                                instanceUrl = 'https://org1.crm.dynamics.com/'
                            }
                        }
                    }
                )
            }
        }

        Resolve-PowerPlatformEnvironmentIdFromBap -OrganizationId 'organization-1' -AccessToken 'token' |
            Should -Be 'environment-1'
    }

    It 'matches an admin API environment by Dataverse URL when the organization ID is absent' {
        Mock Invoke-RestMethod {
            [pscustomobject]@{
                value = @(
                    [pscustomobject]@{
                        name = 'other-environment'
                        properties = [pscustomobject]@{
                            linkedEnvironmentMetadata = [pscustomobject]@{
                                resourceId = 'other-organization'
                                instanceUrl = 'https://other.crm.dynamics.com/'
                            }
                        }
                    }
                    [pscustomobject]@{
                        name = 'environment-2'
                        properties = [pscustomobject]@{
                            linkedEnvironmentMetadata = [pscustomobject]@{
                                resourceId = 'different-organization'
                                instanceUrl = 'https://org2.crm.dynamics.com/'
                            }
                        }
                    }
                )
            }
        }

        Resolve-PowerPlatformEnvironmentIdFromBap -OrganizationId 'organization-2' -AccessToken 'token' -DataverseUrl 'https://org2.crm.dynamics.com' |
            Should -Be 'environment-2'
    }

    It 'falls back to the admin API when the Power Platform environment list is forbidden' {
        Mock Get-BapApiAccessToken { 'admin-token' }
        Mock Invoke-RestMethod {
            if ($Uri -like '*api.powerplatform.com*') {
                throw 'Caller is not an authorized app.'
            }
            [pscustomobject]@{
                value = @(
                    [pscustomobject]@{
                        name = 'environment-1'
                        properties = [pscustomobject]@{
                            linkedEnvironmentMetadata = [pscustomobject]@{
                                resourceId = 'organization-1'
                                instanceUrl = 'https://org1.crm.dynamics.com/'
                            }
                        }
                    }
                )
            }
        }

        Resolve-PowerPlatformEnvironmentId -OrganizationId 'organization-1' -AccessToken 'token' -DataverseUrl 'https://org1.crm.dynamics.com' |
            Should -Be 'environment-1'
        Should -Invoke Get-BapApiAccessToken -Times 1 -Exactly
    }

    It 'reports both API failures when no environment can be resolved' {
        Mock Get-BapApiAccessToken { 'admin-token' }
        Mock Invoke-RestMethod {
            if ($Uri -like '*api.powerplatform.com*') {
                throw 'Caller is not an authorized app.'
            }
            [pscustomobject]@{ value = @() }
        }

        {
            Resolve-PowerPlatformEnvironmentId -OrganizationId 'organization-1' -AccessToken 'token'
        } | Should -Throw '*Power Platform API*Admin API*'
    }
}

Describe 'BUILD SemVer resolution' {
    BeforeEach {
        $script:buildVersionConfig = @{
            buildVersion = @{
                default = '1.0'
                branches = @{
                    main = '2.1'
                    'release/1.x' = '1.4'
                }
            }
        }
    }

    It 'uses branch MAJOR.MINOR and emits a branch-suffixed prerelease version' {
        $version = Resolve-AlmBuildVersion -Config $script:buildVersionConfig -BranchName 'refs/heads/main' -RunNumber 42 -Provider github
        $version.Version | Should -Be '2.1.42-main'
        $version.TagName | Should -Be 'v2.1.42-main'
        $version.PSObject.Properties.Name | Should -Not -Contain 'StableVersion'
        $version.PSObject.Properties.Name | Should -Not -Contain 'StableTagName'
        $azdoVersion = Resolve-AlmBuildVersion -Config $script:buildVersionConfig -BranchName 'main' -RunNumber 42 -Provider azdo
        $azdoVersion.Version | Should -Be $version.Version
    }

    It 'maps branch MAJOR.MINOR to the solution Major.Build base' {
        $baseVersion = Resolve-AlmBranchBaseVersion -Config $script:buildVersionConfig -BranchName 'refs/heads/main'
        $baseVersion.Major | Should -Be 2
        $baseVersion.Build | Should -Be 1
        $baseVersion.MajorMinor | Should -Be '2.1'
        $baseVersion.HasBranchOverride | Should -BeTrue
    }

    It 'uses the configured default for an unlisted branch and normalizes branch separators' {
        $version = Resolve-AlmBuildVersion -Config $script:buildVersionConfig -BranchName 'feature/new-ui' -RunNumber 7 -Provider azdo
        $version.Version | Should -Be '1.0.7-feature-new-ui'
        $version.BranchName | Should -Be 'feature/new-ui'
        (Resolve-AlmBranchBaseVersion -Config $script:buildVersionConfig -BranchName 'feature/new-ui').HasBranchOverride | Should -BeFalse
        $featureVersion = Resolve-AlmBuildVersion -Config $script:buildVersionConfig -BranchName 'feat/abc' -RunNumber 8 -Provider github
        $featureVersion.Version | Should -Be '1.0.8-feat-abc'
        $numericVersion = Resolve-AlmBuildVersion -Config $script:buildVersionConfig -BranchName '01' -RunNumber 9 -Provider github
        $numericVersion.Version | Should -Be '1.0.9-b01'
    }

    It 'rejects missing, malformed, and invalid version inputs' {
        { Resolve-AlmBuildVersion -Config @{} -BranchName main -RunNumber 1 -Provider github } | Should -Throw '*buildVersion.default*'
        { Resolve-AlmBuildVersion -Config @{ buildVersion = @{ default = '01.2' } } -BranchName main -RunNumber 1 -Provider github } | Should -Throw '*Invalid MAJOR.MINOR*'
        { Resolve-AlmBranchBaseVersion -Config @{ buildVersion = @{ default = '2147483648.2' } } -BranchName main } | Should -Throw '*32-bit integer*'
        { Resolve-AlmBuildVersion -Config $script:buildVersionConfig -BranchName main -RunNumber '01' -Provider github } | Should -Throw '*SemVer PATCH*'
        { Resolve-AlmBuildVersion -Config $script:buildVersionConfig -BranchName 'refs/tags/v1.2.3' -RunNumber 1 -Provider github } | Should -Throw '*requires a branch ref*'
    }

    It 'writes build-version metadata that retains the exact source BUILD identity' {
        $metadataPath = Write-AlmBuildVersionInfo `
            -ArtifactsPath $TestDrive `
            -BuildVersion (Resolve-AlmBuildVersion -Config $script:buildVersionConfig -BranchName main -RunNumber 42 -Provider github) `
            -RunId 123456 `
            -SourceCommit ('a' * 40)
        $metadata = Get-Content -LiteralPath $metadataPath -Raw | ConvertFrom-Json
        $metadata.version | Should -Be '2.1.42-main'
        $metadata.runId | Should -Be '123456'
        $metadata.sourceCommit | Should -Be ('a' * 40)
        $metadata.PSObject.Properties.Name | Should -Not -Contain 'stableVersion'
        $metadata.PSObject.Properties.Name | Should -Not -Contain 'stableTag'
    }

    It 'uses the shared metadata writer in the GitHub BUILD action' {
        $actionPath = Join-Path $repoRoot '.github/actions/build/action.yml'
        $action = Get-Content -LiteralPath $actionPath -Raw

        $action | Should -Match '\bWrite-AlmBuildVersionInfo\b'
        $action | Should -Not -Match '\bWrite-AlmBuildVersionMetadata\b'
        (Get-Command Write-AlmBuildVersionInfo).Name | Should -Be 'Write-AlmBuildVersionInfo'
    }
}

Describe 'Pipeline hooks' {
    It 'accepts missing, null, and empty hook configuration under strict mode' -ForEach @(
        @{ Config = @{} }
        @{ Config = @{ hooks = $null } }
        @{ Config = @{ hooks = @{} } }
        @{ Config = @{ hooks = @{ preBuild = $null } } }
        @{ Config = @{ hooks = @{ preBuild = @() } } }
    ) {
        Set-StrictMode -Version Latest
        { Invoke-Hook -HookType preBuild -BaseDirectory $TestDrive -Config $Config } | Should -Not -Throw
    }

    It 'passes required and additional context to a string hook path' {
        $hookPath = Join-Path $TestDrive 'hook.ps1'
        Set-Content -LiteralPath $hookPath -Value 'param($Context); $Context'
        $config = @{ hooks = @{ preBuild = $hookPath } }
        $context = Invoke-Hook -HookType preBuild -BaseDirectory $TestDrive -Config $config -AdditionalContext @{ Extra = 42 }
        $context.HookType | Should -Be preBuild
        $context.BaseDirectory | Should -Be $TestDrive
        $context.Extra | Should -Be 42
        $context.Config | Should -Be $config
    }

    It 'runs unmarked and marked hooks when Dataverse is enabled but skips marked hooks when Dataverse is disabled' {
        $runMarker = Join-Path $TestDrive 'hook-run.log'
        $unmarkedPath = Join-Path $TestDrive 'unmarked.ps1'
        $markedPath = Join-Path $TestDrive 'marked.ps1'
        Set-Content -LiteralPath $unmarkedPath -Value "param(`$Context); Add-Content -LiteralPath '$($runMarker.Replace("'", "''"))' -Value 'unmarked'"
        Set-Content -LiteralPath $markedPath -Value "param(`$Context); Add-Content -LiteralPath '$($runMarker.Replace("'", "''"))' -Value 'marked'"
        $hooks = @{
            preBuild = @(
                $unmarkedPath
                @{ path = $markedPath; skipWhenDataverseDisabled = $true }
            )
        }

        $enabledConfig = @{ hooks = $hooks }
        Invoke-Hook -HookType preBuild -BaseDirectory $TestDrive -Config $enabledConfig
        @(Get-Content -LiteralPath $runMarker) | Should -Be @('unmarked', 'marked')

        Remove-Item -LiteralPath $runMarker -Force
        $disabledConfig = @{ requiresDataverse = $false; hooks = $hooks }
        $messages = [System.Collections.Generic.List[string]]::new()
        Mock Write-Host { $messages.Add([string]$Object[0]) }
        Invoke-Hook -HookType preBuild -BaseDirectory $TestDrive -Config $disabledConfig
        @(Get-Content -LiteralPath $runMarker) | Should -Be @('unmarked')
        ($messages -join "`n") | Should -Match "Skipping preBuild hook '.*marked.ps1'"
    }

    It 'rejects malformed hook entries before running them' {
        { Get-AlmHookEntries -Config @{ hooks = @{ preBuild = @(@{ path = 'a.ps1'; requiresDataverse = $true }) } } -HookType preBuild } |
            Should -Throw '*unsupported properties: requiresDataverse*Supported properties: path, skipWhenDataverseDisabled*'
        { Get-AlmHookEntries -Config @{ hooks = @{ preBuild = @(@{ path = 'a.ps1'; skipWhenDataverseDisabled = 'yes' }) } } -HookType preBuild } |
            Should -Throw '*skipWhenDataverseDisabled must be `$true or `$false*'
        { Get-AlmHookEntries -Config @{ hooks = @{ preBuild = @(@{ skipWhenDataverseDisabled = $true }) } } -HookType preBuild } |
            Should -Throw '*must specify a non-empty path*'
        { Get-AlmHookEntries -Config @{ hooks = @{ preBuild = @(42) } } -HookType preBuild } |
            Should -Throw '*must be a script path string or a hashtable*'
    }

    It 'rejects missing hook scripts' {
        { Invoke-Hook -HookType preBuild -BaseDirectory $TestDrive -Config @{ hooks = @{ preBuild = 'missing-hook.ps1' } } } | Should -Throw '*Hook script not found*'
    }

    It 'propagates hook failures rather than continuing' {
        $hookPath = Join-Path $TestDrive 'failure.ps1'
        Set-Content -LiteralPath $hookPath -Value "param(`$Context); throw 'Hook operation failed'"
        { Invoke-Hook -HookType preBuild -BaseDirectory $TestDrive -Config @{ hooks = @{ preBuild = @($hookPath) } } } | Should -Throw '*Hook operation failed*'
    }

    It 'redacts resolved infrastructure module values from default hook diagnostics' {
        $hookPath = Join-Path $TestDrive 'logging-hook.ps1'
        Set-Content -LiteralPath $hookPath -Value 'param($Context)'
        $config = @{
            hooks = @{ preBuild = $hookPath }
            modules = @(
                [pscustomobject]@{
                    Type = 'bicep'
                    Source = 'main.bicep'
                    IsPath = $true
                    Scope = @{ type = 'resourceGroup'; subscriptionId = 'resolved-subscription'; resourceGroup = 'resolved-resource-group' }
                    Parameters = @{ secretValue = 'resolved-super-secret' }
                }
            )
        }
        $script:capturedHookLogMessages = [System.Collections.Generic.List[string]]::new()
        Mock Write-Host { $script:capturedHookLogMessages.Add([string]$Object[0]) }
        $savedDebug = $env:ALM_CI_DEBUG
        try {
            $env:ALM_CI_DEBUG = 'true'
            Invoke-Hook -HookType preBuild -BaseDirectory $TestDrive -Config $config
        }
        finally {
            $env:ALM_CI_DEBUG = $savedDebug
        }

        $logText = $script:capturedHookLogMessages -join "`n"
        $logText | Should -Match '\[REDACTED\]'
        $logText | Should -Not -Match 'resolved-super-secret|resolved-subscription|resolved-resource-group'
    }
}

Describe 'PAC authentication' {
    BeforeEach {
        $script:savedExitCode = $global:LASTEXITCODE
        $script:savedPacIdentityEnvironment = @{
            GITHUB_ACTIONS             = $env:GITHUB_ACTIONS
            TF_BUILD                   = $env:TF_BUILD
            AZURE_CLIENT_ID            = $env:AZURE_CLIENT_ID
            AZURE_TENANT_ID            = $env:AZURE_TENANT_ID
            AZURE_CLIENT_SECRET        = $env:AZURE_CLIENT_SECRET
            AZURE_FEDERATED_TOKEN_FILE = $env:AZURE_FEDERATED_TOKEN_FILE
        }
        $env:GITHUB_ACTIONS = $null
        $env:TF_BUILD = $null
        $env:AZURE_CLIENT_ID = $null
        $env:AZURE_TENANT_ID = $null
        $env:AZURE_CLIENT_SECRET = $null
        $env:AZURE_FEDERATED_TOKEN_FILE = $null
        Mock Get-Command { [pscustomobject]@{ Source = 'Invoke-TestPac' } } -ParameterFilter { $Name -eq 'pac' }
        Mock Invoke-TestPac { $global:LASTEXITCODE = 0; 'Authenticated' }
    }

    AfterEach {
        $global:LASTEXITCODE = $script:savedExitCode
        foreach ($name in $script:savedPacIdentityEnvironment.Keys) {
            [System.Environment]::SetEnvironmentVariable($name, $script:savedPacIdentityEnvironment[$name])
        }
    }

    It 'creates and validates an authentication profile' {
        Initialize-PacAuthentication
        Should -Invoke Invoke-TestPac -Times 1 -Exactly -ParameterFilter { $Operation -eq 'create' }
        Should -Invoke Invoke-TestPac -Times 1 -Exactly -ParameterFilter { $Operation -eq 'who' }
    }

    It 'uses GitHub federation when the runner exposes OIDC identity inputs' {
        $env:GITHUB_ACTIONS = 'true'
        $env:AZURE_CLIENT_ID = '00000000-0000-0000-0000-000000000001'
        $env:AZURE_TENANT_ID = '00000000-0000-0000-0000-000000000002'

        Initialize-PacAuthentication -Quiet

        Should -Invoke Invoke-TestPac -Times 1 -Exactly -ParameterFilter {
            $Operation -eq 'create' -and
            $args -contains '--githubFederated' -and
            $args -contains '--applicationId' -and
            $args -contains '00000000-0000-0000-0000-000000000001' -and
            $args -contains '--tenant' -and
            $args -contains '00000000-0000-0000-0000-000000000002'
        }
        Should -Invoke Invoke-TestPac -Times 0 -Exactly -ParameterFilter { $args -contains '--managedIdentity' }
    }

    It 'uses Azure DevOps federation on an agent without a federated-token file' {
        $env:TF_BUILD = 'True'
        $env:AZURE_CLIENT_ID = '00000000-0000-0000-0000-000000000001'
        $env:AZURE_TENANT_ID = '00000000-0000-0000-0000-000000000002'

        Initialize-PacAuthentication -Quiet

        Should -Invoke Invoke-TestPac -Times 1 -Exactly -ParameterFilter {
            $Operation -eq 'create' -and
            $args -contains '--azureDevOpsFederated' -and
            $args -contains '--applicationId' -and
            $args -contains '00000000-0000-0000-0000-000000000001' -and
            $args -contains '--tenant' -and
            $args -contains '00000000-0000-0000-0000-000000000002'
        }
        Should -Invoke Invoke-TestPac -Times 0 -Exactly -ParameterFilter { $args -contains '--managedIdentity' }
    }

    It 'uses explicit service principal credentials when a client secret is configured' {
        $env:AZURE_CLIENT_ID = '00000000-0000-0000-0000-000000000001'
        $env:AZURE_TENANT_ID = '00000000-0000-0000-0000-000000000002'
        $env:AZURE_CLIENT_SECRET = 'example-secret'

        Initialize-PacAuthentication -Quiet

        Should -Invoke Invoke-TestPac -Times 1 -Exactly -ParameterFilter {
            $Operation -eq 'create' -and
            $args -contains '--clientSecret' -and
            $args -contains 'example-secret'
        }
    }

    It 'creates and selects a profile for the target environment' {
        Initialize-PacAuthentication -Url 'https://example.crm.dynamics.com' -Quiet
        Should -Invoke Invoke-TestPac -Times 1 -Exactly -ParameterFilter {
            $Area -eq 'auth' -and $Operation -eq 'create' -and
            $args -contains '--environment' -and
            $args -contains 'https://example.crm.dynamics.com'
        }
        Should -Invoke Invoke-TestPac -Times 1 -Exactly -ParameterFilter {
            $Area -eq 'env' -and $Operation -eq 'select' -and
            $args -contains '--environment' -and
            $args -contains 'https://example.crm.dynamics.com'
        }
    }

    It 'selects an existing profile when creation fails' {
        Mock Invoke-TestPac { $global:LASTEXITCODE = 1; 'Profile exists' } -ParameterFilter { $Operation -eq 'create' }
        Initialize-PacAuthentication -Quiet -Url 'https://example.crm.dynamics.com'
        Should -Invoke Invoke-TestPac -Times 1 -Exactly -ParameterFilter { $Area -eq 'auth' -and $Operation -eq 'select' }
        Should -Invoke Invoke-TestPac -Times 1 -Exactly -ParameterFilter {
            $Area -eq 'env' -and $Operation -eq 'select' -and
            $args -contains 'https://example.crm.dynamics.com'
        }
    }

    It 'reports target environment selection failures' {
        Mock Invoke-TestPac { $global:LASTEXITCODE = 1; 'Environment selection failed' } -ParameterFilter { $Area -eq 'env' -and $Operation -eq 'select' }
        { Initialize-PacAuthentication -Url 'https://example.crm.dynamics.com' } |
            Should -Throw '*PAC environment selection failed*'
    }

    It 'reports creation and selection failures' {
        Mock Invoke-TestPac { $global:LASTEXITCODE = 1; 'Authentication failed' }
        { Initialize-PacAuthentication } | Should -Throw '*Failed to establish PAC authentication*'
    }

    It 'rejects a profile that fails identity validation' {
        Mock Invoke-TestPac { $global:LASTEXITCODE = 1; 'Identity failed' } -ParameterFilter { $Operation -eq 'who' }
        { Initialize-PacAuthentication } | Should -Throw '*PAC authentication validation failed*'
    }

    It 'fails clearly when PAC is unavailable' {
        Mock Get-Command { $null } -ParameterFilter { $Name -eq 'pac' }
        { Initialize-PacAuthentication } | Should -Throw '*pac) is not available*'
    }
}

Describe 'Checked native commands' {
    BeforeAll {
        # Model the output/exit-code split of a native process without starting another executable.
        function Invoke-TestNativeCommand {
            param([int]$ExitCode)
            $global:LASTEXITCODE = $ExitCode
            'command output'
        }
    }

    BeforeEach {
        $script:savedExitCode = $global:LASTEXITCODE
    }

    AfterEach {
        $global:LASTEXITCODE = $script:savedExitCode
    }

    It 'returns output on success' {
        Invoke-CheckedNativeCommand -Command Invoke-TestNativeCommand -Arguments 0 | Should -Be 'command output'
    }

    It 'throws on nonzero exit codes instead of reporting success' {
        { Invoke-CheckedNativeCommand -Command Invoke-TestNativeCommand -Arguments 7 } | Should -Throw '*exit code 7*'
    }

    It 'allows explicitly expected failures' {
        Invoke-CheckedNativeCommand -Command Invoke-TestNativeCommand -Arguments 7 -AllowFailure | Should -Be 'command output'
    }
}

Describe 'Configuration merging' {
    It 'preserves explicit false and zero under strict mode' {
        Set-StrictMode -Version Latest
        $merged = Merge-AlmConfigValue -DefaultValue @{ enabled = $true; count = 4 } -OverrideValue @{ enabled = $false; count = 0 }
        $merged.enabled | Should -BeFalse
        $merged.count | Should -Be 0
    }

    It 'merges nested keys and concatenates arrays' {
        $merged = Merge-AlmConfigValue -DefaultValue @{ nested = @{ first = 1 }; items = @('default') } -OverrideValue @{ nested = @{ second = 2 }; items = @('custom') }
        $merged.nested.first | Should -Be 1
        $merged.nested.second | Should -Be 2
        $merged.items | Should -Be @('default', 'custom')
    }

    It 'keeps empty arrays as arrays rather than null' {
        Set-StrictMode -Version Latest
        $merged = @{ items = (Merge-AlmConfigValue -DefaultValue @() -OverrideValue @()) }
        $merged.items.Length | Should -Be 0 -Because 'strict mode throws on a null value, so this also proves the array survived'
    }

    It 'preserves defaults for null overrides' {
        Merge-AlmConfigValue -DefaultValue 'default' -OverrideValue $null | Should -Be 'default'
    }
}

Describe 'Declarative configuration data entries' {
    It 'returns no entries when the data setting is absent or null' {
        @(Get-AlmDataEntry -Config @{}).Count | Should -Be 0
        @(Get-AlmDataEntry -Config @{ data = $null }).Count | Should -Be 0
    }

    It 'accepts a table name string and derives its default folder' {
        $entry = @(Get-AlmDataEntry -Config @{ data = @('contoso_category') })[0]
        $entry.TableName | Should -Be 'contoso_category'
        $entry.Path | Should -Be 'data/contoso_category'
        ($entry.IdProperties -join ',') | Should -Be 'Id'
        $entry.MatchOn | Should -BeNullOrEmpty
        $entry.OnDelete | Should -Be 'delete'
        $entry.FetchXml | Should -Be ''
    }

    It 'maps simple properties to cmdlet parameters and derives a natural-key match' {
        $entry = @(Get-AlmDataEntry -Config @{
            data = @(@{
                tableName       = 'contoso_setting'
                path            = 'data/settings/'
                columns         = @('contoso_name', 'contoso_value')
                filterValues    = @(@{ 'contoso_name:Like' = 'App.%' })
                excludeFilterOr = $false
                activeOnly      = $true
                orderBy         = 'contoso_name'
                top             = 10
                idProperties    = @('contoso_name')
                noUpdateColumns = @('contoso_value')
            })
        })[0]

        $entry.Path | Should -Be 'data/settings'
        ($entry.ExportParameters.Columns -join ',') | Should -Be 'contoso_name,contoso_value'
        $entry.ExportParameters.FilterValues[0]['contoso_name:Like'] | Should -Be 'App.%'
        $entry.ExportParameters.ExcludeFilterOr | Should -BeFalse
        $entry.ExportParameters.ActiveOnly | Should -BeTrue
        $entry.ExportParameters.OrderBy | Should -Be 'contoso_name'
        $entry.ExportParameters.Top | Should -Be 10
        $entry.DeployParameters.NoUpdateColumns | Should -Be 'contoso_value'
        @($entry.MatchOn).Count | Should -Be 1
        ($entry.MatchOn[0] -join ',') | Should -Be 'contoso_name'
        $entry.DeleteParameters.MatchOn[0][0] | Should -Be 'contoso_name'
    }

    It 'normalizes a nested matchOn fallback list' {
        $entry = @(Get-AlmDataEntry -Config @{
            data = @(@{ tableName = 'contact'; matchOn = @(@('emailaddress1'), @('firstname', 'lastname')) })
        })[0]

        @($entry.MatchOn).Count | Should -Be 2
        ($entry.MatchOn[0] -join ',') | Should -Be 'emailaddress1'
        ($entry.MatchOn[1] -join ',') | Should -Be 'firstname,lastname'
    }

    It 'rejects mixed flat and nested matchOn sets' {
        { Get-AlmDataEntry -Config @{ data = @(@{ tableName = 'contact'; matchOn = @('emailaddress1', @('firstname', 'lastname')) }) } } |
            Should -Throw '*mixes nested and flat*'
    }

    It 'infers tableName from FetchXML and passes it as the query' {
        $entry = @(Get-AlmDataEntry -Config @{
            data = @(@{
                path     = 'data/queues'
                fetchXml = '<fetch><entity name="queue"><attribute name="queueid" /><filter><condition attribute="name" operator="like" value="Contoso%" /></filter></entity></fetch>'
            })
        })[0]

        $entry.TableName | Should -Be 'queue'
        $entry.ExportParameters.ContainsKey('FetchXml') | Should -BeTrue
        $entry.ExportParameters.Count | Should -Be 1
    }

    It 'rejects invalid FetchXML and conflicting simple query properties' {
        { Get-AlmDataEntry -Config @{ data = @(@{ fetchXml = '<fetch>' }) } } | Should -Throw '*not valid XML*'
        { Get-AlmDataEntry -Config @{ data = @(@{ fetchXml = '<fetch><entity name="queue" /></fetch>'; columns = @('name') }) } } |
            Should -Throw '*FetchXML controls itself*'
        { Get-AlmDataEntry -Config @{ data = @(@{ fetchXml = '<fetch><entity name="queue" /><entity name="account" /></fetch>' }) } } |
            Should -Throw '*exactly one top-level <entity>*'
    }

    It 'requires the tableName to match the FetchXML entity' {
        { Get-AlmDataEntry -Config @{ data = @(@{ tableName = 'account'; fetchXml = '<fetch><entity name="queue" /></fetch>' }) } } |
            Should -Throw '*does not match the fetchXml entity name*'
    }

    It 'rejects unknown properties, relative-path escapes and duplicate folders' {
        { Get-AlmDataEntry -Config @{ data = @(@{ tableName = 'contact'; column = @('name') }) } } |
            Should -Throw '*unknown properties: column*'
        { Get-AlmDataEntry -Config @{ data = @(@{ tableName = 'contact'; path = '../outside' }) } } |
            Should -Throw "*'..' segments*"
        { Get-AlmDataEntry -Config @{ data = @(@{ tableName = 'contact'; path = '/outside' }) } } |
            Should -Throw '*must be relative*'
        { Get-AlmDataEntry -Config @{ data = @(@{ tableName = 'a'; path = 'data/shared' }, @{ tableName = 'b'; path = 'data/shared' }) } } |
            Should -Throw '*also used by another entry*'
    }

    It 'rejects contradictory deploy options' {
        { Get-AlmDataEntry -Config @{ data = @(@{ tableName = 'contact'; columns = @('a'); excludeColumns = @('b') }) } } |
            Should -Throw '*must not combine*columns*'
        { Get-AlmDataEntry -Config @{ data = @(@{ tableName = 'contact'; upsert = $true }) } } |
            Should -Throw '*requires matchOn*'
        { Get-AlmDataEntry -Config @{ data = @(@{ tableName = 'contact'; upsert = $true; createOnly = $true; matchOn = @('a') }) } } |
            Should -Throw "*must not combine 'upsert'*"
    }

    It 'requires identifying columns to be present in the export column list' {
        { Get-AlmDataEntry -Config @{ data = @(@{ tableName = 'contact'; columns = @('fullname'); idProperties = @('emailaddress1') }) } } |
            Should -Throw "*columns* must include column 'emailaddress1'*"
        { Get-AlmDataEntry -Config @{ data = @(@{ tableName = 'contact'; columns = @('emailaddress1'); matchOn = @('fullname') }) } } |
            Should -Throw "*columns* must include column 'fullname'*"
        { Get-AlmDataEntry -Config @{ data = @(@{ tableName = 'contact'; excludeColumns = @('emailaddress1'); idProperties = @('emailaddress1') }) } } |
            Should -Throw "*excludeColumns* must not exclude column 'emailaddress1'*"
        $entry = @(Get-AlmDataEntry -Config @{ data = @(@{ tableName = 'contact'; columns = @('emailaddress1:Raw'); idProperties = @('emailaddress1') }) })[0]
        $entry.ExportParameters.Columns | Should -Be 'emailaddress1:Raw'
    }

    It 'validates onDelete and deleteState' {
        $entry = @(Get-AlmDataEntry -Config @{
            data = @(@{ tableName = 'contoso_sla_tier'; onDelete = 'deactivate'; deleteState = @{ statecode = 1; statuscode = 'Inactive' } })
        })[0]
        $entry.OnDelete | Should -Be 'deactivate'
        $entry.DeleteState.statuscode | Should -Be 'Inactive'

        { Get-AlmDataEntry -Config @{ data = @(@{ tableName = 'contact'; onDelete = 'archive' }) } } | Should -Throw '*onDelete*'
        { Get-AlmDataEntry -Config @{ data = @(@{ tableName = 'contact'; deleteState = @{ statecode = 1 } }) } } |
            Should -Throw '*only used when*deactivate*'
        { Get-AlmDataEntry -Config @{ data = @(@{ tableName = 'contact'; onDelete = 'deactivate'; deleteState = @{} }) } } |
            Should -Throw '*must set statecode, statuscode*'
    }

    It 'rejects reserved pass-through parameters' {
        { Get-AlmDataEntry -Config @{ data = @(@{ tableName = 'contact'; exportParameters = @{ TableName = 'account' } }) } } |
            Should -Throw "*reserved parameter 'TableName'*"
        { Get-AlmDataEntry -Config @{ data = @(@{ tableName = 'contact'; deployParameters = @{ InputObject = @{} } }) } } |
            Should -Throw "*reserved parameter 'InputObject'*"
    }
}

Describe 'Declarative configuration data parameter resolution' {
    It 'resolves scriptblocks at any nesting depth with the operation context' {
        $resolved = Resolve-AlmDataParameterMap -Parameters @{
            Columns      = @('fixed', { param($Context) "col-$($Context.Target)" })
            FilterValues = @(@{ 'name:Like' = { param($Context) "$($Context.Target)%" } })
        } -Context @{ Target = 'dev' } -EntryLabel "'contact'" -MapName 'exportParameters'

        ($resolved.Columns -join ',') | Should -Be 'fixed,col-dev'
        $resolved.FilterValues[0]['name:Like'] | Should -Be 'dev%'
    }

    It 'unwraps scriptblocks imported from a PSD1 file' {
        $configPath = Join-Path $TestDrive 'data-config.psd1'
        Set-Content -LiteralPath $configPath -Value @'
@{
    data = @(
        @{
            tableName        = 'contact'
            exportParameters = @{ Columns = { param($Context) @("col-$($Context.Target)") } }
        }
    )
}
'@
        $entry = @(Get-AlmDataEntry -Config (Import-PowerShellDataFile -Path $configPath))[0]
        $resolved = Resolve-AlmDataParameterMap -Parameters $entry.ExportParameters -Context @{ Target = 'dev' } -EntryLabel "'contact'" -MapName 'exportParameters'
        ($resolved.Columns -join ',') | Should -Be 'col-dev'
    }

    It 'requires exactly one scriptblock value' {
        { Resolve-AlmDataParameterMap -Parameters @{ Columns = { param($Context) @('a', $Context) } } -Context @{} -EntryLabel "'contact'" -MapName 'exportParameters' } |
            Should -Throw '*must emit exactly one value; emitted 2*'
        { Resolve-AlmDataParameterMap -Parameters @{ Columns = { param($Context) $null = $Context } } -Context @{} -EntryLabel "'contact'" -MapName 'exportParameters' } |
            Should -Throw '*must emit exactly one value; emitted 0*'
    }
}

Describe 'Declarative configuration data dependencies' {
    It 'defaults the job name to the table and depends on every previous job' {
        $entries = @(Get-AlmDataEntry -Config @{
            data = @(
                @{ tableName = 'first' }
                @{ tableName = 'second' }
                @{ tableName = 'third'; dependsOn = @('first') }
            )
        })

        $entries[0].Name | Should -Be 'first'
        @($entries[0].DependsOn).Count | Should -Be 0
        $entries[1].Name | Should -Be 'second'
        ($entries[1].DependsOn -join ',') | Should -Be 'first'
        $entries[1].DependsOnProvided | Should -BeFalse
        ($entries[2].DependsOn -join ',') | Should -Be 'first'
        $entries[2].DependsOnProvided | Should -BeTrue
    }

    It 'treats an explicit empty dependency list as independent jobs' {
        $entries = @(Get-AlmDataEntry -Config @{
            data = @(
                @{ tableName = 'first' }
                @{ tableName = 'second'; dependsOn = @() }
            )
        })

        @($entries[1].DependsOn).Count | Should -Be 0
    }

    It 'allows entries for the same table when names are unique' {
        $entries = @(Get-AlmDataEntry -Config @{
            data = @(
                @{ name = 'team-pass1'; tableName = 'team'; path = 'data/teams-1' }
                @{ name = 'team-pass2'; tableName = 'team'; path = 'data/teams-2'; dependsOn = @('team-pass1') }
            )
        })

        $entries[0].Name | Should -Be 'team-pass1'
        ($entries[1].DependsOn -join ',') | Should -Be 'team-pass1'
    }

    It 'rejects duplicate default job names with a naming hint' {
        { Get-AlmDataEntry -Config @{
            data = @(
                @{ tableName = 'team'; path = 'data/teams-1' }
                @{ tableName = 'team'; path = 'data/teams-2'; dependsOn = @() }
            )
        } } | Should -Throw "*job name 'team' is used more than once*unique 'name'*"
    }

    It 'rejects unknown, self-referencing and cyclic dependencies' {
        { Get-AlmDataEntry -Config @{ data = @(@{ tableName = 'contact'; dependsOn = @('missing') }) } } |
            Should -Throw '*depends on unknown job*'
        { Get-AlmDataEntry -Config @{ data = @(@{ tableName = 'contact'; dependsOn = @('contact') }) } } |
            Should -Throw '*must not depend on itself*'
        { Get-AlmDataEntry -Config @{
            data = @(
                @{ name = 'a'; tableName = 'a'; dependsOn = @('b') }
                @{ name = 'b'; tableName = 'b'; dependsOn = @('a') }
            )
        } } | Should -Throw '*cycle*'
    }

    It 'reads and validates the shared operation timeout' {
        (Get-AlmOperationTimeout -Config @{}) | Should -Be 10800
        (Get-AlmOperationTimeout -Config @{ importTimeoutSeconds = $null }) | Should -Be 10800
        (Get-AlmOperationTimeout -Config @{ importTimeoutSeconds = '' }) | Should -Be 10800
        (Get-AlmOperationTimeout -Config @{ importTimeoutSeconds = 45 }) | Should -Be 45
        { Get-AlmOperationTimeout -Config @{ importTimeoutSeconds = 0 } } | Should -Throw '*importTimeoutSeconds*'
        { Get-AlmOperationTimeout -Config @{ importTimeoutSeconds = '30' } } | Should -Throw '*importTimeoutSeconds*'
    }

    It 'validates dataJobs.maxParallel' {
        (Get-AlmDataJobSetting -Config @{}).maxParallel | Should -Be 2
        (Get-AlmDataJobSetting -Config @{ dataJobs = @{ maxParallel = 1 } }).maxParallel | Should -Be 1
        { Get-AlmDataJobSetting -Config @{ dataJobs = @{ maxParallel = 0 } } } | Should -Throw '*between 1 and 8*'
        { Get-AlmDataJobSetting -Config @{ dataJobs = @{ maxParallel = '2' } } } | Should -Throw '*between 1 and 8*'
        { Get-AlmDataJobSetting -Config @{ dataJobs = @{ maxParallel = 9 } } } | Should -Throw '*between 1 and 8*'
    }
}

Describe 'Data job scheduling' {
    BeforeAll {
        if (-not ('AlmDataSchedulerTestConnection' -as [type])) {
            Add-Type -TypeDefinition @'
public class AlmDataSchedulerTestConnection : System.IDisposable
{
    public static int DisposedCount;
    public AlmDataSchedulerTestConnection Clone(object ignored) { return new AlmDataSchedulerTestConnection(); }
    public void Dispose() { System.Threading.Interlocked.Increment(ref DisposedCount); }
}
public static class AlmDataSchedulerHangSignal
{
    public static System.Threading.ManualResetEventSlim WaitGate = new System.Threading.ManualResetEventSlim(false);
}
'@
        }
        $script:testConnection = [AlmDataSchedulerTestConnection]::new()
    }

    It 'runs default dependency chains in list order' {
        $events = [System.Collections.Generic.List[string]]::new()
        $jobs = @(
            foreach ($name in @('a', 'b', 'c')) {
                [pscustomobject]@{
                    Name              = $name
                    Label             = $name
                    DependsOn         = if ($name -eq 'c') { @('a', 'b') } else { @() }
                    DependsOnProvided = $true
                    ForceSequential   = $false
                    Events            = $events
                    Action            = { param($Task) $Task.Events.Add($Task.Name) }
                }
            }
        )

        Invoke-AlmDataJobPhase -Jobs $jobs -Phase 'Upsert' -MaxParallel 1 -Connection $script:testConnection

        ($events -join ',') | Should -Be 'a,b,c'
    }

    It 'reverses dependency edges for the deletion phase' {
        $events = [System.Collections.Generic.List[string]]::new()
        $jobs = @(
            [pscustomobject]@{ Name = 'a'; Label = 'a'; DependsOn = @(); DependsOnProvided = $true; ForceSequential = $false; Events = $events; Action = { param($Task) $Task.Events.Add($Task.Name) } }
            [pscustomobject]@{ Name = 'b'; Label = 'b'; DependsOn = @('a'); DependsOnProvided = $true; ForceSequential = $false; Events = $events; Action = { param($Task) $Task.Events.Add($Task.Name) } }
            [pscustomobject]@{ Name = 'c'; Label = 'c'; DependsOn = @('a', 'b'); DependsOnProvided = $true; ForceSequential = $false; Events = $events; Action = { param($Task) $Task.Events.Add($Task.Name) } }
        )

        Invoke-AlmDataJobPhase -Jobs $jobs -Phase 'Delete' -MaxParallel 1 -Connection $script:testConnection -ReverseDependencies

        ($events -join ',') | Should -Be 'c,b,a'
    }

    It 'runs independent explicit jobs concurrently and waits for dependencies' {
        $events = [System.Collections.Concurrent.ConcurrentQueue[string]]::new()
        $sleepingAction = {
            param($Task)
            $Task.Events.Enqueue("start:$($Task.Name)")
            if ($Task.Name -ne 'c') { Start-Sleep -Milliseconds 250 }
            $Task.Events.Enqueue("end:$($Task.Name)")
        }
        $jobs = @(
            [pscustomobject]@{ Name = 'a'; DependsOn = @(); DependsOnProvided = $true; ForceSequential = $false; Events = $events; Action = $sleepingAction }
            [pscustomobject]@{ Name = 'b'; DependsOn = @(); DependsOnProvided = $true; ForceSequential = $false; Events = $events; Action = $sleepingAction }
            [pscustomobject]@{ Name = 'c'; DependsOn = @('a', 'b'); DependsOnProvided = $true; ForceSequential = $false; Events = $events; Action = $sleepingAction }
        )

        Invoke-AlmDataJobPhase -Jobs $jobs -Phase 'Upsert' -MaxParallel 2 -Connection $script:testConnection

        $eventList = @($events.ToArray())
        $startA = [array]::IndexOf($eventList, 'start:a')
        $startB = [array]::IndexOf($eventList, 'start:b')
        $endA = [array]::IndexOf($eventList, 'end:a')
        $endB = [array]::IndexOf($eventList, 'end:b')
        $startC = [array]::IndexOf($eventList, 'start:c')

        ([Math]::Max($startA, $startB)) | Should -BeLessThan ([Math]::Min($endA, $endB))
        $startC | Should -BeGreaterThan $endA
        $startC | Should -BeGreaterThan $endB
        $eventList[-1] | Should -Be 'end:c'
    }

    It 'keeps a phase sequential when any job requests it' {
        $events = [System.Collections.Concurrent.ConcurrentQueue[string]]::new()
        $action = {
            param($Task)
            $Task.Events.Enqueue("start:$($Task.Name)")
            Start-Sleep -Milliseconds 100
            $Task.Events.Enqueue("end:$($Task.Name)")
        }
        $jobs = @(
            [pscustomobject]@{ Name = 'a'; Label = 'a'; DependsOn = @(); DependsOnProvided = $true; ForceSequential = $false; Events = $events; Action = $action }
            [pscustomobject]@{ Name = 'b'; Label = 'b'; DependsOn = @(); DependsOnProvided = $true; ForceSequential = $true; Events = $events; Action = $action }
        )

        Invoke-AlmDataJobPhase -Jobs $jobs -Phase 'Delete' -MaxParallel 2 -Connection $script:testConnection

        $eventList = @($events.ToArray())
        $eventList[0] | Should -Be 'start:a'
        $eventList[1] | Should -Be 'end:a'
        $eventList[2] | Should -Be 'start:b'
        $eventList[3] | Should -Be 'end:b'
    }

    It 'fails a hung parallel worker within the configured wait timeout' {
        $jobs = @(
            [pscustomobject]@{
                Name              = 'hung'
                Label             = 'hung'
                DependsOn         = @()
                DependsOnProvided = $true
                ForceSequential   = $false
                Action            = { param($Task) $null = $Task; Start-Sleep -Seconds 30 }
            }
            [pscustomobject]@{
                Name              = 'also-hung'
                Label             = 'also-hung'
                DependsOn         = @()
                DependsOnProvided = $true
                ForceSequential   = $false
                Action            = { param($Task) $null = $Task; Start-Sleep -Seconds 30 }
            }
        )
        $stopwatch = [System.Diagnostics.Stopwatch]::StartNew()
        { Invoke-AlmDataJobPhase -Jobs $jobs -Phase 'Export' -MaxParallel 2 -Connection $script:testConnection -WaitTimeoutSeconds 1 } |
            Should -Throw "*Configuration data Export jobs timed out after 1 seconds*'hung'*"
        $stopwatch.Elapsed.TotalSeconds | Should -BeLessThan 10
    }

    It 'accepts the maximum integer wait timeout without overflow' {
        $jobs = @(
            [pscustomobject]@{ Name = 'a'; Label = 'a'; DependsOn = @(); DependsOnProvided = $true; ForceSequential = $false; Action = { param($Task) $null = $Task } }
            [pscustomobject]@{ Name = 'b'; Label = 'b'; DependsOn = @(); DependsOnProvided = $true; ForceSequential = $false; Action = { param($Task) $null = $Task } }
        )
        { Invoke-AlmDataJobPhase -Jobs $jobs -Phase 'Upsert' -MaxParallel 2 -Connection $script:testConnection -WaitTimeoutSeconds 2147483647 } |
            Should -Not -Throw
    }

    It 'returns promptly without disposing clones when a worker is non-interruptible' {
        [AlmDataSchedulerTestConnection]::DisposedCount = 0
        [AlmDataSchedulerHangSignal]::WaitGate.Reset()
        $jobs = @(
            [pscustomobject]@{
                Name              = 'blocked-a'
                Label             = 'blocked-a'
                DependsOn         = @()
                DependsOnProvided = $true
                ForceSequential   = $false
                Action            = { param($Task) $null = $Task; [AlmDataSchedulerHangSignal]::WaitGate.Wait() }
            }
            [pscustomobject]@{
                Name              = 'blocked-b'
                Label             = 'blocked-b'
                DependsOn         = @()
                DependsOnProvided = $true
                ForceSequential   = $false
                Action            = { param($Task) $null = $Task; [AlmDataSchedulerHangSignal]::WaitGate.Wait() }
            }
        )
        try {
            $stopwatch = [System.Diagnostics.Stopwatch]::StartNew()
            { Invoke-AlmDataJobPhase -Jobs $jobs -Phase 'Export' -MaxParallel 2 -Connection $script:testConnection -WaitTimeoutSeconds 1 } |
                Should -Throw "*Configuration data Export jobs timed out after 1 seconds*'blocked-a'*"
            # Async stop plus one-second bounded wait; synchronous Stop-Job would
            # remain blocked in WaitGate until the test releases it below.
            $stopwatch.Elapsed.TotalSeconds | Should -BeLessThan 4
            [AlmDataSchedulerTestConnection]::DisposedCount | Should -Be 0
        }
        finally {
            [AlmDataSchedulerHangSignal]::WaitGate.Set()
            Start-Sleep -Milliseconds 200
        }
    }

    It 'reports the failing job and stops remaining work' {
        $events = [System.Collections.Concurrent.ConcurrentQueue[string]]::new()
        $jobs = @(
            [pscustomobject]@{
                Name              = 'fails'
                DependsOn         = @()
                DependsOnProvided = $true
                ForceSequential   = $false
                Events            = $events
                Action            = { throw 'expected failure' }
            }
            [pscustomobject]@{
                Name              = 'waits'
                DependsOn         = @('fails')
                DependsOnProvided = $true
                ForceSequential   = $false
                Events            = $events
                Action            = { param($Task) $Task.Events.Enqueue($Task.Name) }
            }
        )

        { Invoke-AlmDataJobPhase -Jobs $jobs -Phase 'Export' -MaxParallel 2 -Connection $script:testConnection } |
            Should -Throw "*job 'fails' failed*expected failure*"
        @($events.ToArray()) | Should -Not -Contain 'waits'
    }

    It 'runs parallel worker actions against the worker session state' {
        # A scriptblock keeps the session state where it was created. If the worker
        # invoked the caller's action directly, that action would read this variable
        # from the caller's session state on a worker thread and race the scheduler.
        $events = [System.Collections.Concurrent.ConcurrentQueue[string]]::new()
        $callerOnlyValue = 'visible-to-caller-session-state'
        $action = {
            param($Task)
            $Task.Events.Enqueue([string]$ExecutionContext.SessionState.PSVariable.GetValue('callerOnlyValue'))
        }
        $jobs = @(
            [pscustomobject]@{ Name = 'a'; DependsOn = @(); DependsOnProvided = $true; ForceSequential = $false; Events = $events; Action = $action }
            [pscustomobject]@{ Name = 'b'; DependsOn = @(); DependsOnProvided = $true; ForceSequential = $false; Events = $events; Action = $action }
        )

        Invoke-AlmDataJobPhase -Jobs $jobs -Phase 'Upsert' -MaxParallel 2 -Connection $script:testConnection

        $observedValues = @($events.ToArray())
        $observedValues.Count | Should -Be 2
        $observedValues | Should -Not -Contain $callerOnlyValue
    }
}
