BeforeAll {
    $repoRoot = Split-Path $PSScriptRoot -Parent
    . (Join-Path $repoRoot 'pipelines/scripts/common.ps1')
    . (Join-Path $repoRoot 'pipelines/scripts/cmr-apps.ps1')
    function Get-DataverseWhoAmI {}

    function Write-CmrTestProject {
        param(
            [Parameter(Mandatory)][string]$Path,
            [Parameter(Mandatory)][string]$AppId,
            [Parameter(Mandatory)][string]$EnvironmentId,
            [string]$DisplayName = 'Contacts',
            [string]$Cloud = ''
        )

        New-Item -ItemType Directory -Path $Path -Force | Out-Null
        $config = [ordered]@{
            appId = $AppId
            environmentId = $EnvironmentId
            appDisplayName = $DisplayName
            repoType = 'native'
            buildPath = 'dist'
            connectionReferences = @{
                '11111111-2222-3333-4444-555555555555' = @{
                    id = '/providers/Microsoft.PowerApps/apis/shared_commondataserviceforapps'
                    displayName = 'Microsoft Dataverse'
                    dataSources = @('commondataserviceforapps', 'contact')
                    authenticationType = 'Oauth'
                    dataSets = @{
                        current = @{
                            dataSources = @{
                                contact = @{
                                    tableName = 'contacts'
                                }
                            }
                        }
                    }
                }
            }
        }
        if (-not [string]::IsNullOrWhiteSpace($Cloud)) {
            $config.cloud = $Cloud
        }
        $config | ConvertTo-Json -Depth 20 | Set-Content -LiteralPath (Join-Path $Path 'ms.config.json')
        Set-Content -LiteralPath (Join-Path $Path 'package.json') -Value '{"scripts":{"build":"vite build"}}'
        Set-Content -LiteralPath (Join-Path $Path 'package-lock.json') -Value '{"lockfileVersion":3,"packages":{}}'
    }

    function Write-CmrTestArtifact {
        param(
            [Parameter(Mandatory)][string]$ArtifactsPath,
            [Parameter(Mandatory)][string]$AppId,
            [string]$TargetDisplayName = 'Contacts (ALM4Dataverse)',
            [string]$DeploymentMode = 'artifact',
            [string]$BuildPath = 'dist',
            [string]$BuildEntryPoint = 'index.html',
            [string]$Cloud = 'public',
            [object[]]$ConnectionReferences = @(
                @{
                    name = '11111111-2222-3333-4444-555555555555'
                    connectorId = 'shared_commondataserviceforapps'
                    usedSharedConnection = $false
                    connectionReference = @{
                        id = '/providers/Microsoft.PowerApps/apis/shared_commondataserviceforapps'
                        displayName = 'Microsoft Dataverse'
                        dataSources = @('commondataserviceforapps', 'contact')
                        authenticationType = 'Oauth'
                        dataSets = @{
                            current = @{
                                dataSources = @{
                                    contact = @{ tableName = 'contacts' }
                                }
                            }
                        }
                    }
                }
            )
        )

        $appPath = Join-Path $ArtifactsPath (Join-Path 'cmr-apps' $AppId)
        $buildPathRoot = Join-Path $appPath $BuildPath
        New-Item -ItemType Directory -Path $buildPathRoot -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $buildPathRoot $BuildEntryPoint) -Value '<html>contacts</html>'
        if ($DeploymentMode -eq 'source') {
            $sourceRoot = Join-Path $appPath 'source'
            New-Item -ItemType Directory -Path (Join-Path $sourceRoot 'src') -Force | Out-Null
            Set-Content -LiteralPath (Join-Path $sourceRoot 'package.json') -Value '{"scripts":{"build":"npm run build"}}'
            Set-Content -LiteralPath (Join-Path $sourceRoot 'package-lock.json') -Value '{"lockfileVersion":3,"packages":{}}'
            Set-Content -LiteralPath (Join-Path $sourceRoot 'src/main.ts') -Value 'export const app = true'
        }
        $manifest = [ordered]@{
            schemaVersion = 4
            schema = ''
            targetDisplayName = $TargetDisplayName
            deploymentMode = $DeploymentMode
            buildPath = $BuildPath
            buildCommand = 'npm run build'
            buildEntryPoint = $BuildEntryPoint
            cloud = $Cloud
            version = '0.0'
            connectionReferences = $ConnectionReferences
        }
        $manifest | ConvertTo-Json -Depth 50 | Set-Content -LiteralPath (Join-Path $appPath 'cmr-app.json')
        return $appPath
    }

    function Invoke-CmrTestNpm {
        $script:cmrObservedAuth = @{
            UseServicePrincipal = $env:MS_CLI_USE_SP_AUTH
            ClientId = $env:MS_CLI_SP_CLIENT_ID
            ClientSecret = $env:MS_CLI_SP_CLIENT_SECRET
            TenantId = $env:MS_CLI_SP_TENANT_ID
            CI = $env:CI
            UseHttpForward = $env:MS_CLI_USE_HTTP_FORWARD
            ForwardUrl = $env:MS_CLI_HTTP_FORWARD_URL
            ForwardToken = $env:MS_CLI_HTTP_FORWARD_AUTH_TOKEN
            ForwardTenantId = $env:MS_CLI_HTTP_FORWARD_TENANT_ID
        }
        $global:LASTEXITCODE = 0
        '{"ok":true}'
    }
}

Describe 'CMR app configuration and build artifacts' {
    It 'rejects malformed or duplicate app keys and invalid deployment modes' {
        $sourceRoot = Join-Path $TestDrive 'source'
        New-Item -ItemType Directory -Path $sourceRoot -Force | Out-Null

        @(Get-CmrAppEntry -Config @{ cmrApps = @() } -BaseDirectory $sourceRoot -AllowMissingProject) | Should -HaveCount 0

        {
            Get-CmrAppEntry -Config @{ cmrApps = @('not a key!') } -BaseDirectory $sourceRoot -AllowMissingProject
        } | Should -Throw '*must contain a valid key*'

        {
            Get-CmrAppEntry -Config @{ cmrApps = @(@{ key = 'contacts'; deploymentMode = 'unknown' }) } -BaseDirectory $sourceRoot -AllowMissingProject
        } | Should -Throw '*deploymentMode*invalid*'

        {
            Get-CmrAppEntry -Config @{ cmrApps = @(@{ key = 'Contacts' }, @{ key = 'contacts' }) } -BaseDirectory $sourceRoot -AllowMissingProject
        } | Should -Throw '*Duplicate CMR app key*'

        {
            Get-CmrAppEntry -Config @{ cmrApps = @(@{ key = 'customer-contacts' }, @{ key = 'customer_contacts' }) } -BaseDirectory $sourceRoot -AllowMissingProject
        } | Should -Throw "*both use provider variable 'CMR_CONNECTION_REF_customer_contacts'*"

        {
            Get-CmrAppEntry -Config @{ cmrApps = @(@{ key = 'contacts'; sourceNamePattern = '[' }) } -BaseDirectory $sourceRoot -AllowMissingProject
        } | Should -Throw '*not a valid regular expression*'

        {
            Get-CmrAppEntry -Config @{ cmrApps = @(@{ key = 'contacts'; sourceNamePattern = 42 }) } -BaseDirectory $sourceRoot -AllowMissingProject
        } | Should -Throw '*sourceNamePattern*app ''contacts''*must be a string*'
    }

    It 'fails explicitly when the CMR CLI returns no output' {
        { ConvertFrom-CmrCliOutput -Output '' -Operation 'app list' } |
            Should -Throw '*CMR CLI operation*app list*returned no output*'
    }

    It 'builds client assets and stages only deployment metadata without source identifiers' {
        $sourceRoot = Join-Path $TestDrive 'source'
        $artifactRoot = Join-Path $TestDrive 'artifacts'
        $appId = [guid]::NewGuid().ToString()
        $environmentId = [guid]::NewGuid().ToString()
        $appPath = Join-Path $sourceRoot (Join-Path 'cmr-apps' $appId)
        Write-CmrTestProject -Path $appPath -AppId $appId -EnvironmentId $environmentId
        New-Item -ItemType Directory -Path $artifactRoot -Force | Out-Null

        Mock Invoke-CmrNpmCommand {}
        Mock Invoke-CmrCli {
            if ($Arguments -contains 'pack') {
                $buildPath = Join-Path $WorkingDirectory 'dist'
                New-Item -ItemType Directory -Path $buildPath -Force | Out-Null
                Set-Content -LiteralPath (Join-Path $buildPath 'index.html') -Value '<html>built</html>'
            }
            '{}'
        }

        Build-CmrApp -Config @{
            cmrApps = @($appId)
            cmrCliVersion = '1.0.1'
            cmrNodeVersion = '24.11.1'
        } -SourceDirectory $sourceRoot -ArtifactStagingDirectory $artifactRoot

        $artifactAppPath = Join-Path $artifactRoot (Join-Path 'cmr-apps' $appId)
        Test-Path (Join-Path $artifactAppPath 'dist/index.html') | Should -BeTrue
        Test-Path (Join-Path $artifactAppPath 'cmr-app.json') | Should -BeTrue
        Test-Path (Join-Path $artifactAppPath 'ms.config.json') | Should -BeFalse
        Test-Path (Join-Path $artifactAppPath 'package.json') | Should -BeFalse
        Test-Path (Join-Path $artifactAppPath 'package-lock.json') | Should -BeFalse
        $manifestText = Get-Content -LiteralPath (Join-Path $artifactAppPath 'cmr-app.json') -Raw
        $manifestText | Should -Not -Match ([regex]::Escape($appId))
        $manifestText | Should -Not -Match ([regex]::Escape($environmentId))
        $manifest = $manifestText | ConvertFrom-Json
        $manifest.schemaVersion | Should -Be 4
        $manifest.connectionReferences[0].name | Should -Be '11111111-2222-3333-4444-555555555555'
        $manifest.connectionReferences[0].connectorId | Should -Be 'shared_commondataserviceforapps'
        $manifest.connectionReferences[0].usedSharedConnection | Should -BeFalse
        $manifest.connectionReferences[0].connectionReference.id | Should -Be '/providers/Microsoft.PowerApps/apis/shared_commondataserviceforapps'
        $manifest.connectionReferences[0].connectionReference.displayName | Should -Be 'Microsoft Dataverse'
        $manifest.connectionReferences[0].connectionReference.dataSources | Should -Contain 'contact'
        $manifest.connectionReferences[0].connectionReference.dataSets.current.dataSources.contact.tableName | Should -Be 'contacts'
        Should -Invoke Invoke-CmrNpmCommand -Times 1 -Exactly -ParameterFilter { $Arguments -contains 'ci' }
        Should -Invoke Invoke-CmrCli -Times 1 -Exactly -ParameterFilter { $Arguments -contains 'pack' }
    }

    It 'records no data sources when the source app has no connection references' {
        $sourceRoot = Join-Path $TestDrive 'no-datasource-source'
        $artifactRoot = Join-Path $TestDrive 'no-datasource-artifacts'
        $appId = [guid]::NewGuid().ToString()
        $environmentId = [guid]::NewGuid().ToString()
        $appPath = Join-Path $sourceRoot (Join-Path 'cmr-apps' $appId)
        Write-CmrTestProject -Path $appPath -AppId $appId -EnvironmentId $environmentId
        $configPath = Join-Path $appPath 'ms.config.json'
        $config = Get-Content -LiteralPath $configPath -Raw | ConvertFrom-Json -AsHashtable
        $config['connectionReferences'] = @{}
        $config | ConvertTo-Json -Depth 20 | Set-Content -LiteralPath $configPath
        New-Item -ItemType Directory -Path $artifactRoot -Force | Out-Null
        Mock Invoke-CmrNpmCommand {}
        Mock Invoke-CmrCli {
            $buildPath = Join-Path $WorkingDirectory 'dist'
            New-Item -ItemType Directory -Path $buildPath -Force | Out-Null
            Set-Content -LiteralPath (Join-Path $buildPath 'index.html') -Value '<html>built</html>'
            '{}'
        }

        Build-CmrApp -Config @{
            cmrApps = @($appId)
            cmrCliVersion = '1.2.0'
            cmrNodeVersion = '24.11.1'
        } -SourceDirectory $sourceRoot -ArtifactStagingDirectory $artifactRoot

        $manifestPath = Join-Path (Join-Path $artifactRoot (Join-Path 'cmr-apps' $appId)) 'cmr-app.json'
        $manifest = Get-Content -LiteralPath $manifestPath -Raw | ConvertFrom-Json -AsHashtable
        @($manifest['connectionReferences']).Count | Should -Be 0
    }

    It 'stages filtered source files when source deployment is configured' {
        $sourceRoot = Join-Path $TestDrive 'source'
        $artifactRoot = Join-Path $TestDrive 'artifacts'
        $appId = [guid]::NewGuid().ToString()
        $environmentId = [guid]::NewGuid().ToString()
        $appPath = Join-Path $sourceRoot (Join-Path 'cmr-apps' $appId)
        Write-CmrTestProject -Path $appPath -AppId $appId -EnvironmentId $environmentId
        New-Item -ItemType Directory -Path (Join-Path $appPath 'src'), (Join-Path $appPath 'dist'), (Join-Path $appPath 'node_modules/example') -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $appPath 'src/main.ts') -Value 'export const app = true'
        Set-Content -LiteralPath (Join-Path $appPath 'dist/index.html') -Value '<html>built</html>'
        Set-Content -LiteralPath (Join-Path $appPath 'node_modules/example/index.js') -Value 'dependency'
        New-Item -ItemType Directory -Path $artifactRoot -Force | Out-Null
        Mock Invoke-CmrNpmCommand {}
        Mock Invoke-CmrCli { '{}' }

        Build-CmrApp -Config @{
            cmrApps = @(@{ key = $appId; deploymentMode = 'source' })
            cmrCliVersion = '1.0.1'
            cmrNodeVersion = '24.11.1'
        } -SourceDirectory $sourceRoot -ArtifactStagingDirectory $artifactRoot

        $sourceArtifact = Join-Path $artifactRoot (Join-Path (Join-Path 'cmr-apps' $appId) 'source')
        Test-Path (Join-Path $sourceArtifact 'src/main.ts') | Should -BeTrue
        Test-Path (Join-Path $sourceArtifact 'package-lock.json') | Should -BeTrue
        Test-Path (Join-Path $sourceArtifact 'ms.config.json') | Should -BeFalse
        Test-Path (Join-Path $sourceArtifact 'node_modules') | Should -BeFalse
        Test-Path (Join-Path $sourceArtifact 'dist') | Should -BeFalse
        $manifest = Get-Content -LiteralPath (Join-Path (Split-Path $sourceArtifact -Parent) 'cmr-app.json') -Raw | ConvertFrom-Json
        $manifest.deploymentMode | Should -Be 'source'
        $manifest.buildCommand | Should -Be 'npm run build'
    }

    It 'ignores linked files inside excluded node_modules when staging source' {
        $sourceRoot = Join-Path $TestDrive 'source-linked-dependencies'
        $artifactRoot = Join-Path $TestDrive 'artifacts-linked-dependencies'
        $appId = [guid]::NewGuid().ToString()
        $appPath = Join-Path $sourceRoot (Join-Path 'cmr-apps' $appId)
        Write-CmrTestProject -Path $appPath -AppId $appId -EnvironmentId ([guid]::NewGuid().ToString())
        New-Item -ItemType Directory -Path (Join-Path $appPath 'src'), (Join-Path $appPath 'dist'), (Join-Path $appPath 'node_modules/example') -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $appPath 'src/main.ts') -Value 'export const app = true'
        Set-Content -LiteralPath (Join-Path $appPath 'dist/index.html') -Value '<html>built</html>'
        Set-Content -LiteralPath (Join-Path $appPath 'node_modules/example/index.js') -Value 'dependency'
        $linkPath = Join-Path $appPath 'node_modules/example/linked-tool'
        if ($IsWindows) {
            New-Item -ItemType Junction -Path $linkPath -Target (Join-Path $appPath 'src') | Out-Null
        }
        else {
            New-Item -ItemType SymbolicLink -Path $linkPath -Target (Join-Path $appPath 'src') | Out-Null
        }
        New-Item -ItemType Directory -Path $artifactRoot -Force | Out-Null
        Mock Invoke-CmrNpmCommand {}
        Mock Invoke-CmrCli { '{}' }

        Build-CmrApp -Config @{
            cmrApps = @(@{ key = $appId; deploymentMode = 'source' })
            cmrCliVersion = '1.0.1'
            cmrNodeVersion = '24.11.1'
        } -SourceDirectory $sourceRoot -ArtifactStagingDirectory $artifactRoot

        $sourceArtifact = Join-Path $artifactRoot (Join-Path (Join-Path 'cmr-apps' $appId) 'source')
        Test-Path (Join-Path $sourceArtifact 'src/main.ts') | Should -BeTrue
        Test-Path (Join-Path $sourceArtifact 'node_modules') | Should -BeFalse
    }

    It 'rejects secret-like filenames in the source deployment payload' {
        $sourceRoot = Join-Path $TestDrive 'source'
        $artifactRoot = Join-Path $TestDrive 'artifacts'
        $appId = [guid]::NewGuid().ToString()
        $appPath = Join-Path $sourceRoot (Join-Path 'cmr-apps' $appId)
        Write-CmrTestProject -Path $appPath -AppId $appId -EnvironmentId ([guid]::NewGuid().ToString())
        New-Item -ItemType Directory -Path (Join-Path $appPath 'src'), (Join-Path $appPath 'dist') -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $appPath 'src/client-private.key') -Value 'not-a-secret'
        Set-Content -LiteralPath (Join-Path $appPath 'dist/index.html') -Value '<html>built</html>'
        New-Item -ItemType Directory -Path $artifactRoot -Force | Out-Null
        Mock Invoke-CmrNpmCommand {}
        Mock Invoke-CmrCli { '{}' }

        {
            Build-CmrApp -Config @{
                cmrApps = @(@{ key = $appId; deploymentMode = 'source' })
                cmrCliVersion = '1.0.1'
                cmrNodeVersion = '24.11.1'
            } -SourceDirectory $sourceRoot -ArtifactStagingDirectory $artifactRoot
        } | Should -Throw '*unsafe file*client-private.key*'
    }
}

Describe 'CMR connection reference metadata' {
    It 'captures arbitrary connector and dataset metadata without a source shared connection ID' {
        $appConfig = @{
            connectionReferences = @{
                '11111111-2222-3333-4444-555555555555' = @{
                    id = '/providers/Microsoft.PowerApps/apis/shared_commondataserviceforapps'
                    displayName = 'Microsoft Dataverse'
                    dataSources = @('commondataserviceforapps', 'contact')
                    authenticationType = 'Oauth'
                    dataSets = @{
                        current = @{
                            dataSources = @{
                                contact = @{ tableName = 'contacts' }
                            }
                        }
                    }
                }
                '22222222-3333-4444-5555-666666666666' = @{
                    id = '/providers/Microsoft.PowerApps/apis/shared_office365'
                    displayName = 'Office 365 Outlook'
                    dataSources = @('shared_office365', 'SendEmailV2')
                    authenticationType = 'Oauth'
                    sharedConnectionId = 'source-office-connection'
                    allowedActions = @('SendEmailV2')
                }
                '33333333-4444-5555-6666-777777777777' = @{
                    id = '/providers/Microsoft.PowerApps/apis/shared_sharepointonline'
                    displayName = 'SharePoint'
                    dataSources = @('shared_sharepointonline', 'GetItems')
                    authenticationType = 'ServicePrincipalOauth'
                    sharedConnectionId = 'source-sharepoint-connection'
                    dataSets = @{
                        'https://contoso.sharepoint.com/sites/dev' = @{
                            dataSources = @{
                                GetItems = @{
                                    tableName = 'Shared Documents'
                                    allowedActions = @('get')
                                }
                            }
                        }
                    }
                }
            }
        }

        $plans = @(Get-CmrConnectionReferencePlan -AppConfig $appConfig)

        $plans.Count | Should -Be 3
        $dataverse = @($plans | Where-Object ConnectorId -eq 'shared_commondataserviceforapps')[0]
        $dataverse.ConnectionReferenceName | Should -Be '11111111-2222-3333-4444-555555555555'
        $dataverse.DisplayName | Should -Be 'Microsoft Dataverse'
        $dataverse.UsedSharedConnection | Should -BeFalse
        $dataverse.ConnectionReference['dataSets']['current']['dataSources']['contact']['tableName'] | Should -Be 'contacts'
        $dataverse.ConnectionReference['authenticationType'] | Should -Be 'Oauth'

        $office = @($plans | Where-Object ConnectorId -eq 'shared_office365')[0]
        $office.UsedSharedConnection | Should -BeTrue
        $office.ConnectionReference.Contains('sharedConnectionId') | Should -BeFalse
        $office.ConnectionReference['authenticationType'] | Should -Be 'Oauth'
        $office.ConnectionReference['dataSources'] | Should -Contain 'SendEmailV2'
        $office.ConnectionReference['allowedActions'] | Should -Contain 'SendEmailV2'

        $sharePoint = @($plans | Where-Object ConnectorId -eq 'shared_sharepointonline')[0]
        $sharePoint.UsedSharedConnection | Should -BeTrue
        $sharePoint.ConnectionReference.Contains('sharedConnectionId') | Should -BeFalse
        $sharePoint.ConnectionReference['dataSets']['https://contoso.sharepoint.com/sites/dev']['dataSources']['GetItems']['tableName'] | Should -Be 'Shared Documents'

        $office.ConnectionReference['allowedActions'] = @('Changed')
        $appConfig['connectionReferences']['22222222-3333-4444-5555-666666666666']['allowedActions'] | Should -Contain 'SendEmailV2'

        @(Get-CmrConnectionReferencePlan -AppConfig @{ connectionReferences = @{} }).Count | Should -Be 0
        @(Get-CmrConnectionReferencePlan -AppConfig @{}).Count | Should -Be 0
    }

    It 'rejects malformed connection reference metadata' {
        { Get-CmrConnectionReferencePlan -AppConfig @{ connectionReferences = 'not-a-hashtable' } } |
            Should -Throw '*connectionReferences must be a hashtable*'
        { Get-CmrConnectionReferencePlan -AppConfig @{ connectionReferences = @{ ref = 'not-a-reference' } } } |
            Should -Throw '*connection reference is invalid*'
        { Get-CmrConnectionReferencePlan -AppConfig @{ connectionReferences = @{ ref = @{ id = 'invalid'; displayName = 'x' } } } } |
            Should -Throw '*invalid connector identifier*'
        { Get-CmrConnectionReferencePlan -AppConfig @{ connectionReferences = @{ ref = @{ id = '/providers/Microsoft.PowerApps/apis/shared_office365' } } } } |
            Should -Throw '*has no displayName*'
        { Get-CmrConnectionReferencePlan -AppConfig @{ connectionReferences = @{ ref = @{ id = '/providers/Microsoft.PowerApps/apis/shared_office365'; displayName = 'Office'; dataSources = 'shared_office365' } } } } |
            Should -Throw '*invalid dataSources metadata*'
        { Get-CmrConnectionReferencePlan -AppConfig @{ connectionReferences = @{ ref = @{ id = '/providers/Microsoft.PowerApps/apis/shared_office365'; displayName = 'Office'; dataSources = @('') } } } } |
            Should -Throw '*invalid dataSources metadata*'
        { Get-CmrConnectionReferencePlan -AppConfig @{ connectionReferences = @{ ref = @{ id = '/providers/Microsoft.PowerApps/apis/shared_office365'; displayName = 'Office'; dataSets = 'bad' } } } } |
            Should -Throw '*invalid dataSets metadata*'
        { Get-CmrConnectionReferencePlan -AppConfig @{ connectionReferences = @{ ref = @{ id = '/providers/Microsoft.PowerApps/apis/shared_office365'; displayName = 'Office'; authenticationType = 5 } } } } |
            Should -Throw '*invalid authenticationType*'
        { Get-CmrConnectionReferencePlan -AppConfig @{ connectionReferences = @{ ref = @{ id = '/providers/Microsoft.PowerApps/apis/shared_office365'; displayName = 'Office'; sharedConnectionId = 5 } } } } |
            Should -Throw '*invalid sharedConnectionId*'
    }

    It 'resolves CMR environment IDs from POWER_PLATFORM_ENVIRONMENT_ID when Dataverse is not required' {
        $savedDataverseUrl = $env:DATAVERSE_URL
        $savedEnvironmentId = $env:POWER_PLATFORM_ENVIRONMENT_ID
        try {
            $env:DATAVERSE_URL = 'https://example.crm.dynamics.com'
            $env:POWER_PLATFORM_ENVIRONMENT_ID = $null
            { Resolve-CmrEnvironmentId -EnvironmentContext @{} -RequireEnvironmentVariable } |
                Should -Throw '*POWER_PLATFORM_ENVIRONMENT_ID is required*'
            $env:POWER_PLATFORM_ENVIRONMENT_ID = '12345678-1234-1234-1234-1234567890ab'
            $environmentContext = @{}
            Resolve-CmrEnvironmentId -EnvironmentContext $environmentContext -RequireEnvironmentVariable | Should -Be '12345678-1234-1234-1234-1234567890ab'
            $environmentContext['EnvironmentId'] | Should -Be '12345678-1234-1234-1234-1234567890ab'
        }
        finally {
            $env:DATAVERSE_URL = $savedDataverseUrl
            $env:POWER_PLATFORM_ENVIRONMENT_ID = $savedEnvironmentId
        }
    }

    It 'uses the Dataverse-derived environment instead of a stale POWER_PLATFORM_ENVIRONMENT_ID when Dataverse is required' {
        $savedDataverseUrl = $env:DATAVERSE_URL
        $savedEnvironmentId = $env:POWER_PLATFORM_ENVIRONMENT_ID
        try {
            $env:DATAVERSE_URL = 'https://example.crm.dynamics.com'
            $env:POWER_PLATFORM_ENVIRONMENT_ID = '12345678-1234-1234-1234-1234567890ab'
            Mock Get-DataverseWhoAmI { @{ OrganizationId = 'organization-id' } }
            Mock Get-PowerPlatformApiAccessToken { 'token' }
            Mock Resolve-PowerPlatformEnvironmentId { 'aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee' }
            $environmentContext = @{}
            Resolve-CmrEnvironmentId -EnvironmentContext $environmentContext | Should -Be 'aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee'
            Should -Invoke Resolve-PowerPlatformEnvironmentId -Times 1 -Exactly
        }
        finally {
            $env:DATAVERSE_URL = $savedDataverseUrl
            $env:POWER_PLATFORM_ENVIRONMENT_ID = $savedEnvironmentId
        }
    }

    It 'reads target connection IDs from the per-app CMR_CONNECTION_REF variable' {
        $variableName = Get-CmrConnectionReferenceVariableName -AppKey 'customer-contacts'
        $variableName | Should -Be 'CMR_CONNECTION_REF_customer_contacts'
        $savedVariable = [Environment]::GetEnvironmentVariable($variableName)
        try {
            $envVar = $variableName
            [Environment]::SetEnvironmentVariable($envVar, '{"ref-one":"target-connection-id","ref-two":" target-connection-two "}')
            $connectionIds = Get-CmrConnectionReferenceMap -Key 'customer-contacts'
            $connectionIds.Count | Should -Be 2
            $connectionIds['ref-one'] | Should -Be 'target-connection-id'
            $connectionIds['ref-two'] | Should -Be 'target-connection-two'
            (Get-CmrConnectionReferenceMap -Key 'other-app').Count | Should -Be 0

            [Environment]::SetEnvironmentVariable($envVar, '')
            (Get-CmrConnectionReferenceMap -Key 'customer-contacts').Count | Should -Be 0

            [Environment]::SetEnvironmentVariable($envVar, '{"private":"secret-value"')
            try {
                Get-CmrConnectionReferenceMap -Key 'customer-contacts'
                throw 'Expected invalid JSON to fail.'
            }
            catch {
                $_.Exception.Message | Should -Match "$variableName is not valid JSON"
                $_.Exception.Message | Should -Not -Match 'secret-value'
            }
            [Environment]::SetEnvironmentVariable($envVar, '["private"]')
            { Get-CmrConnectionReferenceMap -Key 'customer-contacts' } | Should -Throw "$variableName must be a JSON object*"
            [Environment]::SetEnvironmentVariable($envVar, '{"":"id"}')
            { Get-CmrConnectionReferenceMap -Key 'customer-contacts' } | Should -Throw '*empty connection reference name*'
            [Environment]::SetEnvironmentVariable($envVar, '{"ref":""}')
            { Get-CmrConnectionReferenceMap -Key 'customer-contacts' } | Should -Throw '*non-empty target connection ID string*'
            [Environment]::SetEnvironmentVariable($envVar, '{"ref":{"sharedConnectionId":"id"}}')
            { Get-CmrConnectionReferenceMap -Key 'customer-contacts' } | Should -Throw '*non-empty target connection ID string*'
            [Environment]::SetEnvironmentVariable($envVar, '{"ref":5}')
            { Get-CmrConnectionReferenceMap -Key 'customer-contacts' } | Should -Throw '*non-empty target connection ID string*'
        }
        finally {
            [Environment]::SetEnvironmentVariable($variableName, $savedVariable)
        }
    }
}

Describe 'CMR target project configuration' {
    It 'keeps source connector metadata and substitutes only target connection IDs' {
        $manifest = @{
            schema = ''
            buildCommand = 'npm run build'
            buildEntryPoint = 'index.html'
            buildPath = 'dist'
            cloud = 'public'
            version = '0.0'
            connectionReferences = @(
                @{
                    name = 'ref-sharepoint'
                    connectorId = 'shared_sharepointonline'
                    usedSharedConnection = $true
                    connectionReference = @{
                        id = '/providers/Microsoft.PowerApps/apis/shared_sharepointonline'
                        displayName = 'SharePoint'
                        dataSources = @('shared_sharepointonline', 'GetItems')
                        authenticationType = 'ServicePrincipalOauth'
                        dataSets = @{
                            'https://contoso.sharepoint.com/sites/dev' = @{
                                dataSources = @{ GetItems = @{ tableName = 'Shared Documents'; allowedActions = @('get') } }
                            }
                        }
                    }
                }
                @{
                    name = 'ref-dataverse'
                    connectorId = 'shared_commondataserviceforapps'
                    usedSharedConnection = $false
                    connectionReference = @{
                        id = '/providers/Microsoft.PowerApps/apis/shared_commondataserviceforapps'
                        displayName = 'Microsoft Dataverse'
                        dataSources = @('commondataserviceforapps', 'contact')
                        authenticationType = 'Oauth'
                        dataSets = @{
                            current = @{
                                dataSources = @{ contact = @{ tableName = 'contacts' } }
                            }
                        }
                    }
                }
            )
        }
        $arguments = @{
            Manifest = $manifest
            TargetDisplayName = 'Contacts'
            AppId = 'aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee'
            EnvironmentId = '12345678-1234-1234-1234-1234567890ab'
            DeploymentMode = 'artifact'
            ConnectionReferenceOverrides = @{ 'ref-sharepoint' = 'target-sharepoint-connection' }
        }

        $config = Get-CmrTargetProjectConfig @arguments
        $sharePoint = $config['connectionReferences']['ref-sharepoint']
        $sharePoint['sharedConnectionId'] | Should -Be 'target-sharepoint-connection'
        $sharePoint['authenticationType'] | Should -Be 'ServicePrincipalOauth'
        $sharePoint['dataSources'] | Should -Contain 'GetItems'
        $sharePoint['dataSets']['https://contoso.sharepoint.com/sites/dev']['dataSources']['GetItems']['tableName'] | Should -Be 'Shared Documents'
        $sharePoint['dataSets']['https://contoso.sharepoint.com/sites/dev']['dataSources']['GetItems']['allowedActions'] | Should -Contain 'get'

        $dataverse = $config['connectionReferences']['ref-dataverse']
        $dataverse.Contains('sharedConnectionId') | Should -BeFalse
        $dataverse['authenticationType'] | Should -Be 'Oauth'
        $dataverse['dataSets']['current']['dataSources']['contact']['tableName'] | Should -Be 'contacts'

        $manifest['connectionReferences'][0]['connectionReference'].Contains('sharedConnectionId') | Should -BeFalse
    }

    It 'requires IDs for shared source references and rejects unexpected or invalid shared metadata' {
        $manifest = @{
            schema = ''
            buildCommand = 'npm run build'
            buildEntryPoint = 'index.html'
            buildPath = 'dist'
            cloud = 'public'
            version = '0.0'
            connectionReferences = @(
                @{
                    name = 'shared-action'
                    connectorId = 'shared_office365'
                    usedSharedConnection = $true
                    connectionReference = @{
                        id = '/providers/Microsoft.PowerApps/apis/shared_office365'
                        displayName = 'Office 365 Outlook'
                        dataSources = @('shared_office365', 'SendEmailV2')
                        authenticationType = 'Oauth'
                        allowedActions = @('SendEmailV2')
                    }
                }
                @{
                    name = 'shared-table'
                    connectorId = 'shared_sql'
                    usedSharedConnection = $true
                    connectionReference = @{
                        id = '/providers/Microsoft.PowerApps/apis/shared_sql'
                        displayName = 'SQL Server'
                        dataSources = @('shared_sql', 'GetRows')
                        authenticationType = 'SqlAuthentication'
                        dataSets = @{
                            default = @{
                                dataSources = @{ GetRows = @{ tableName = 'dbo.Orders'; allowedActions = @('get') } }
                            }
                        }
                    }
                }
                @{
                    name = 'sso-dataverse'
                    connectorId = 'shared_commondataserviceforapps'
                    usedSharedConnection = $false
                    connectionReference = @{
                        id = '/providers/Microsoft.PowerApps/apis/shared_commondataserviceforapps'
                        displayName = 'Microsoft Dataverse'
                        dataSources = @('commondataserviceforapps', 'contact')
                        authenticationType = 'Oauth'
                    }
                }
            )
        }
        $arguments = @{
            Manifest = $manifest
            TargetDisplayName = 'Contacts'
            AppId = 'aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee'
            EnvironmentId = '12345678-1234-1234-1234-1234567890ab'
            DeploymentMode = 'artifact'
        }

        { Get-CmrTargetProjectConfig @arguments -ConnectionReferenceOverrides @{ 'shared-action' = 'target-office' } } |
            Should -Throw '*shared-table*uses a shared connection*source app*CMR_CONNECTION_REF_*'
        { Get-CmrTargetProjectConfig @arguments -ConnectionReferenceOverrides @{ 'shared-action' = 'target-office'; 'shared-table' = 'target-sql'; 'sso-dataverse' = 'extra-id' } } |
            Should -Throw '*configures a connection ID for ''sso-dataverse''*does not use a shared connection*'
        { Get-CmrTargetProjectConfig @arguments -ConnectionReferenceOverrides @{ 'shared-action' = ''; 'shared-table' = 'target-sql' } } |
            Should -Throw '*connection ID for reference ''shared-action'' must be a non-empty string*'
        { Get-CmrTargetProjectConfig @arguments -ConnectionReferenceOverrides @{ 'shared-action' = @{ sharedConnectionId = 'target-office' }; 'shared-table' = 'target-sql' } } |
            Should -Throw '*connection ID for reference ''shared-action'' must be a non-empty string*'
        { Get-CmrTargetProjectConfig @arguments -ConnectionReferenceOverrides @{ 'shared-action' = 'target-office'; 'shared-table' = 'target-sql' } } |
            Should -Not -Throw

        $missingActions = @{
            schema = ''
            buildCommand = 'npm run build'
            buildEntryPoint = 'index.html'
            buildPath = 'dist'
            cloud = 'public'
            version = '0.0'
            connectionReferences = @(
                @{
                    name = 'missing-actions'
                    connectorId = 'shared_office365'
                    usedSharedConnection = $true
                    connectionReference = @{
                        id = '/providers/Microsoft.PowerApps/apis/shared_office365'
                        displayName = 'Office 365 Outlook'
                        dataSources = @('shared_office365')
                    }
                }
            )
        }
        { Get-CmrTargetProjectConfig -Manifest $missingActions -TargetDisplayName 'Contacts' -AppId 'a' -EnvironmentId 'b' -DeploymentMode 'artifact' -ConnectionReferenceOverrides @{ 'missing-actions' = 'target-office' } } |
            Should -Throw '*connector-level allowedActions*'

        $badActions = @{
            schema = ''
            buildCommand = 'npm run build'
            buildEntryPoint = 'index.html'
            buildPath = 'dist'
            cloud = 'public'
            version = '0.0'
            connectionReferences = @(
                @{
                    name = 'missing-actions'
                    connectorId = 'shared_office365'
                    usedSharedConnection = $true
                    connectionReference = @{
                        id = '/providers/Microsoft.PowerApps/apis/shared_office365'
                        displayName = 'Office 365 Outlook'
                        dataSources = @('shared_office365')
                        allowedActions = @()
                    }
                }
            )
        }
        { Get-CmrTargetProjectConfig -Manifest $badActions -TargetDisplayName 'Contacts' -AppId 'a' -EnvironmentId 'b' -DeploymentMode 'artifact' -ConnectionReferenceOverrides @{ 'missing-actions' = 'target-office' } } |
            Should -Throw '*non-empty array of action names*'

        $missingTableActions = @{
            schema = ''
            buildCommand = 'npm run build'
            buildEntryPoint = 'index.html'
            buildPath = 'dist'
            cloud = 'public'
            version = '0.0'
            connectionReferences = @(
                @{
                    name = 'table-actions'
                    connectorId = 'shared_sql'
                    usedSharedConnection = $true
                    connectionReference = @{
                        id = '/providers/Microsoft.PowerApps/apis/shared_sql'
                        displayName = 'SQL Server'
                        dataSources = @('shared_sql')
                        dataSets = @{ default = @{ dataSources = @{ GetRows = @{ tableName = 'dbo.Orders' } } } }
                    }
                }
            )
        }
        { Get-CmrTargetProjectConfig -Manifest $missingTableActions -TargetDisplayName 'Contacts' -AppId 'a' -EnvironmentId 'b' -DeploymentMode 'artifact' -ConnectionReferenceOverrides @{ 'table-actions' = 'target-sql' } } |
            Should -Throw '*every table data source must declare allowedActions*'

        $badTableMetadata = @{
            schema = ''
            buildCommand = 'npm run build'
            buildEntryPoint = 'index.html'
            buildPath = 'dist'
            cloud = 'public'
            version = '0.0'
            connectionReferences = @(
                @{
                    name = 'table-ref'
                    connectorId = 'shared_sql'
                    usedSharedConnection = $true
                    connectionReference = @{
                        id = '/providers/Microsoft.PowerApps/apis/shared_sql'
                        displayName = 'SQL Server'
                        dataSources = @('shared_sql')
                        dataSets = @{ default = @{ dataSources = @{ GetRows = 'bad' } } }
                    }
                }
            )
        }
        { Get-CmrTargetProjectConfig -Manifest $badTableMetadata -TargetDisplayName 'Contacts' -AppId 'a' -EnvironmentId 'b' -DeploymentMode 'artifact' -ConnectionReferenceOverrides @{ 'table-ref' = 'target-sql' } } |
            Should -Throw '*has invalid metadata*'

        $badDataSetValue = @{
            schema = ''
            buildCommand = 'npm run build'
            buildEntryPoint = 'index.html'
            buildPath = 'dist'
            cloud = 'public'
            version = '0.0'
            connectionReferences = @(
                @{
                    name = 'table-ref'
                    connectorId = 'shared_sql'
                    usedSharedConnection = $true
                    connectionReference = @{
                        id = '/providers/Microsoft.PowerApps/apis/shared_sql'
                        displayName = 'SQL Server'
                        dataSources = @('shared_sql')
                        dataSets = @{ default = 'bad' }
                    }
                }
            )
        }
        { Get-CmrTargetProjectConfig -Manifest $badDataSetValue -TargetDisplayName 'Contacts' -AppId 'a' -EnvironmentId 'b' -DeploymentMode 'artifact' -ConnectionReferenceOverrides @{ 'table-ref' = 'target-sql' } } |
            Should -Throw '*dataset ''default'' is invalid*'

        $badDataSetSources = @{
            schema = ''
            buildCommand = 'npm run build'
            buildEntryPoint = 'index.html'
            buildPath = 'dist'
            cloud = 'public'
            version = '0.0'
            connectionReferences = @(
                @{
                    name = 'table-ref'
                    connectorId = 'shared_sql'
                    usedSharedConnection = $true
                    connectionReference = @{
                        id = '/providers/Microsoft.PowerApps/apis/shared_sql'
                        displayName = 'SQL Server'
                        dataSources = @('shared_sql')
                        dataSets = @{ default = @{ dataSources = 'bad' } }
                    }
                }
            )
        }
        { Get-CmrTargetProjectConfig -Manifest $badDataSetSources -TargetDisplayName 'Contacts' -AppId 'a' -EnvironmentId 'b' -DeploymentMode 'artifact' -ConnectionReferenceOverrides @{ 'table-ref' = 'target-sql' } } |
            Should -Throw '*dataset ''default'' has invalid dataSources*'

        $invalidField = @{
            schema = ''
            buildCommand = 'npm run build'
            buildEntryPoint = 'index.html'
            buildPath = 'dist'
            cloud = 'public'
            version = '0.0'
            connectionReferences = @(
                @{
                    name = 'field-ref'
                    connectorId = 'shared_office365'
                    usedSharedConnection = $false
                    connectionReference = @{
                        id = 'invalid'
                        displayName = 'Office 365 Outlook'
                    }
                }
            )
        }
        { Get-CmrTargetProjectConfig -Manifest $invalidField -TargetDisplayName 'Contacts' -AppId 'a' -EnvironmentId 'b' -DeploymentMode 'artifact' } |
            Should -Throw '*invalid connector identifier*'

        $performanceFields = @{
            schema = ''
            buildCommand = 'npm run build'
            buildEntryPoint = 'index.html'
            buildPath = 'dist'
            cloud = 'public'
            version = '0.0'
            connectionReferences = @(
                @{
                    name = 'field-ref'
                    connectorId = 'shared_office365'
                    usedSharedConnection = $false
                    connectionReference = @{
                        id = '/providers/Microsoft.PowerApps/apis/shared_office365'
                        displayName = 'Office 365 Outlook'
                    }
                }
            )
        }
        $performanceFields.connectionReferences[0].connectionReference.displayName = ''
        { Get-CmrTargetProjectConfig -Manifest $performanceFields -TargetDisplayName 'Contacts' -AppId 'a' -EnvironmentId 'b' -DeploymentMode 'artifact' } |
            Should -Throw '*has no displayName*'
        $performanceFields.connectionReferences[0].connectionReference.displayName = 'Office'
        $performanceFields.connectionReferences[0].connectionReference.dataSources = 'bad'
        { Get-CmrTargetProjectConfig -Manifest $performanceFields -TargetDisplayName 'Contacts' -AppId 'a' -EnvironmentId 'b' -DeploymentMode 'artifact' } |
            Should -Throw '*invalid dataSources metadata*'
        $performanceFields.connectionReferences[0].connectionReference.dataSources = @('shared_office365')
        $performanceFields.connectionReferences[0].connectionReference.dataSets = 'bad'
        { Get-CmrTargetProjectConfig -Manifest $performanceFields -TargetDisplayName 'Contacts' -AppId 'a' -EnvironmentId 'b' -DeploymentMode 'artifact' } |
            Should -Throw '*invalid dataSets metadata*'
        $performanceFields.connectionReferences[0].connectionReference.dataSets = @{}
        $performanceFields.connectionReferences[0].connectionReference.authenticationType = 5
        { Get-CmrTargetProjectConfig -Manifest $performanceFields -TargetDisplayName 'Contracts' -AppId 'a' -EnvironmentId 'b' -DeploymentMode 'artifact' } |
            Should -Throw '*invalid authenticationType*'
    }
}

Describe 'CMR app role assignments' {
    It 'parses and validates configured role assignment rules for actual platform roles' {
        $sourceRoot = Join-Path $TestDrive 'role-assignments-config'
        $appId = [guid]::NewGuid().ToString()
        $appPath = Join-Path $sourceRoot (Join-Path 'cmr-apps' $appId)
        Write-CmrTestProject -Path $appPath -AppId $appId -EnvironmentId ([guid]::NewGuid().ToString())
        $entry = @(Get-CmrAppEntry -Config @{
                cmrApps = @(@{
                        key   = $appId
                        roleAssignments = @(
                            @{ role = 'MicrosoftAppReader'; principals = @('alice@example.com', '$(TEST_READERS)') }
                            @{ role = 'MicrosoftAppContributor'; principals = '$(TEST_EDITORS)' }
                        )
                    })
            } -BaseDirectory $sourceRoot)[0]
        $entry.RoleAssignmentRules.Count | Should -Be 2
        $entry.RoleAssignmentRules[0].Role | Should -Be 'MicrosoftAppReader'
        @($entry.RoleAssignmentRules[0].Principals) | Should -Be @('alice@example.com', '$(TEST_READERS)')
        $entry.RoleAssignmentRules[1].Role | Should -Be 'MicrosoftAppContributor'
        @($entry.RoleAssignmentRules[1].Principals) | Should -Be @('$(TEST_EDITORS)')

        { Get-CmrAppEntry -Config @{ cmrApps = @(@{ key = $appId; roleAssignments = @{ role = 'MicrosoftAppReader'; principals = 'a@example.com' } }) } -BaseDirectory $sourceRoot } |
            Should -Throw '*must be an array of role rules*'
        { Get-CmrAppEntry -Config @{ cmrApps = @(@{ key = $appId; roleAssignments = @(@{ role = ''; principals = 'a@example.com' }) }) } -BaseDirectory $sourceRoot } |
            Should -Throw '*actual platform role name*'
        { Get-CmrAppEntry -Config @{ cmrApps = @(@{ key = $appId; roleAssignments = @(@{ role = 'Owner'; principals = 'a@example.com' }) }) } -BaseDirectory $sourceRoot } |
            Should -Throw '*actual platform role name*'
        { Get-CmrAppEntry -Config @{ cmrApps = @(@{ key = $appId; roleAssignments = @(@{ role = 'MicrosoftAppReader' }) }) } -BaseDirectory $sourceRoot } |
            Should -Throw '*must specify principals*'
        { Get-CmrAppEntry -Config @{ cmrApps = @(@{ key = $appId; roleAssignments = @(@{ role = 'MicrosoftAppReader'; principals = @{ x = 1 } }) }) } -BaseDirectory $sourceRoot } |
            Should -Throw '*must be a string or an array of strings*'
        { Get-CmrAppEntry -Config @{ cmrApps = @(@{ key = $appId; roleAssignments = @(@{ role = 'MicrosoftAppReader'; principals = @('') }) }) } -BaseDirectory $sourceRoot } |
            Should -Throw '*empty or invalid principal*'
        { Get-CmrAppEntry -Config @{ cmrApps = @(@{ key = $appId; roleAssignments = @(@{ role = 'MicrosoftAppReader'; principals = @('a@example.com'); extra = 1 }) }) } -BaseDirectory $sourceRoot } |
            Should -Throw '*unknown properties: extra*'
        { Get-CmrAppEntry -Config @{ cmrApps = @(@{ key = $appId; roleAssignments = @(@{ role = 'MicrosoftAppReader'; principals = @('a@example.com') }, @{ role = 'microsoftappreader'; principals = @('b@example.com') }) }) } -BaseDirectory $sourceRoot } |
            Should -Throw '*configures role ''microsoftappreader'' more than once*'
    }

    It 'builds role assignment plans from configured static principals and placeholders' {
        $savedPrincipals = $env:ALM_TEST_SHARING_READERS
        $savedEmpty = $env:ALM_TEST_SHARING_EMPTY
        try {
            $env:ALM_TEST_SHARING_READERS = 'bob@example.com, 22222222-3333-4444-5555-666666666666'
            $env:ALM_TEST_SHARING_EMPTY = ''
            $appId = '11111111-2222-3333-4444-555555555555'
            $rules = @(
                [pscustomobject]@{ Role = 'MicrosoftAppReader'; Principals = @('alice@example.com', '$(ALM_TEST_SHARING_READERS)', 'ALICE@example.com') }
                [pscustomobject]@{ Role = 'MicrosoftAppContributor'; Principals = @('$(ALM_TEST_SHARING_EMPTY)') }
                [pscustomobject]@{ Role = 'RepositoryContributor'; Principals = @('admin@example.com') }
            )
            $plan = Get-CmrAppRoleAssignmentPlan -AppId $appId -DeploymentMode 'source' -RoleAssignmentRules $rules
            $reader = @($plan.App['MicrosoftAppReader'])
            $reader.Count | Should -Be 3
            $reader[0].Input | Should -Be 'alice@example.com'
            $reader[1].Email | Should -Be 'bob@example.com'
            $reader[2].ObjectId | Should -Be '22222222-3333-4444-5555-666666666666'
            $reader[2].Principal['id'] | Should -Be '22222222-3333-4444-5555-666666666666'
            @($plan.App['MicrosoftAppContributor']).Count | Should -Be 0
            $repo = @($plan.Repository['RepositoryContributor'])
            $repo.Count | Should -Be 1
            $repo[0].Email | Should -Be 'admin@example.com'

            $artifactPlan = Get-CmrAppRoleAssignmentPlan -AppId $appId -DeploymentMode 'artifact' -RoleAssignmentRules @(
                [pscustomobject]@{ Role = 'MicrosoftAppReader'; Principals = @('alice@example.com') }
            )
            $artifactPlan.App.Count | Should -Be 1
            $artifactPlan.Repository.Count | Should -Be 0

            $emptyPlan = Get-CmrAppRoleAssignmentPlan -AppId $appId -DeploymentMode 'artifact' -RoleAssignmentRules @()
            $emptyPlan.App.Count | Should -Be 0
            $emptyPlan.Repository.Count | Should -Be 0

            { Get-CmrAppRoleAssignmentPlan -AppId $appId -DeploymentMode 'artifact' -RoleAssignmentRules @(
                    [pscustomobject]@{ Role = 'MicrosoftAppReader'; Principals = @('alice@example.com') }
                    [pscustomobject]@{ Role = 'RepositoryContributor'; Principals = @('admin@example.com') }
                ) } | Should -Throw '*repository roles apply only to source deployment mode*'
            { Get-CmrAppRoleAssignmentPlan -AppId $appId -DeploymentMode 'artifact' -RoleAssignmentRules @(
                    [pscustomobject]@{ Role = 'Owner'; Principals = @('alice@example.com') }
                ) } | Should -Throw '*actual platform role name*'
            { Get-CmrAppRoleAssignmentPlan -AppId $appId -DeploymentMode 'artifact' -RoleAssignmentRules @(
                    [pscustomobject]@{ Role = 'MicrosoftAppReader'; Principals = @('alice@example.com') }
                    [pscustomobject]@{ Role = 'microsoftappreader'; Principals = @('bob@example.com') }
                ) } | Should -Throw '*configures role ''microsoftappreader'' more than once*'

            $env:ALM_TEST_SHARING_READERS = $null
            try {
                Get-CmrAppRoleAssignmentPlan -AppId $appId -DeploymentMode 'artifact' -RoleAssignmentRules @(
                    [pscustomobject]@{ Role = 'MicrosoftAppReader'; Principals = @('$(ALM_TEST_SHARING_READERS)') }
                )
                throw 'Expected a missing placeholder variable to fail.'
            }
            catch {
                $_.Exception.Message | Should -Match 'Environment variable ''ALM_TEST_SHARING_READERS'' required by setting'
                $_.Exception.Message | Should -Match 'is missing'
            }

            { Get-CmrAppRoleAssignmentPlan -AppId $appId -DeploymentMode 'artifact' -RoleAssignmentRules @(
                    [pscustomobject]@{ Role = 'MicrosoftAppReader'; Principals = @('not-a-principal') }
                ) } | Should -Throw '*must be an email address or Entra object ID*'
        }
        finally {
            $env:ALM_TEST_SHARING_READERS = $savedPrincipals
            $env:ALM_TEST_SHARING_EMPTY = $savedEmpty
        }
    }

    It 'syncs desired role assignments, paginates existing shares and removes unlisted principals' {
        $environmentId = '12345678-1234-1234-1234-1234567890ab'
        $appId = 'aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee'
        $alice = [pscustomobject]@{ Input = 'alice@example.com'; ObjectId = $null; Email = 'alice@example.com'; Principal = [ordered]@{ email = 'alice@example.com' } }
        $bob = [pscustomobject]@{ Input = 'bob@example.com'; ObjectId = $null; Email = 'bob@example.com'; Principal = [ordered]@{ email = 'bob@example.com' } }
        $guidPrincipal = [pscustomobject]@{ Input = '22222222-3333-4444-5555-666666666666'; ObjectId = '22222222-3333-4444-5555-666666666666'; Email = $null; Principal = [ordered]@{ id = '22222222-3333-4444-5555-666666666666' } }
        $script:cmrShareCalls = [System.Collections.Generic.List[object]]::new()
        Mock Invoke-CmrApi {
            $script:cmrShareCalls.Add([pscustomobject]@{ Method = $Method; Path = $Path; Body = $Body; Operation = $Operation })
            if ($Method -eq 'GET' -and $Path -eq "/appframework/apps/$appId/roleAssignments?api-version=1") {
                return @{
                    value = @(
                        @{ roleAssignmentId = 'assignment-1'; roleDefinitionName = 'MicrosoftAppReader'; principalObjectId = '11111111-1111-1111-1111-111111111111'; principalEmail = 'alice@example.com' }
                        @{ roleAssignmentId = 'assignment-2'; roleDefinitionName = 'MicrosoftAppReader'; principalObjectId = '33333333-3333-3333-3333-333333333333'; principalEmail = 'old@example.com' }
                        @{ roleAssignmentId = 'assignment-3'; roleDefinitionName = 'MicrosoftAppContributor'; principalObjectId = '44444444-4444-4444-4444-444444444444'; principalEmail = 'admin@example.com' }
                    )
                    nextLink = "https://123456781234123412341234567890.ab.environment.api.powerplatform.com/appframework/apps/$appId/roleAssignments?api-version=1&`$skiptoken=next"
                }
            }
            if ($Method -eq 'GET' -and $Path -like "*`$skiptoken=next") {
                return @{
                    value = @(
                        @{ roleAssignmentId = 'assignment-4'; roleDefinitionName = 'MicrosoftAppReader'; principalObjectId = '22222222-3333-4444-5555-666666666666'; principalEmail = '' }
                    )
                }
            }
            if ($Method -eq 'POST') {
                return @{}
            }
            throw "Unexpected CMR API call $Method $Path"
        }

        $result = Sync-CmrRoleAssignment `
            -EnvironmentId $environmentId `
            -ResourcePath "/appframework/apps/$appId" `
            -RoleName 'MicrosoftAppReader' `
            -Principals @($alice, $bob, $guidPrincipal) `
            -Operation 'share app'
        $result.Added | Should -Be 1
        $result.Removed | Should -Be 1
        $getCalls = @($script:cmrShareCalls | Where-Object Method -eq 'GET')
        $getCalls.Count | Should -Be 2
        $postCall = @($script:cmrShareCalls | Where-Object Method -eq 'POST')
        $postCall.Count | Should -Be 1
        $postCall[0].Path | Should -Be "/appframework/apps/$appId/modifyRoleAssignments?api-version=1"
        $postCall[0].Body['put'].Count | Should -Be 1
        $postCall[0].Body['put'][0]['properties']['roleName'] | Should -Be 'MicrosoftAppReader'
        $postCall[0].Body['put'][0]['properties']['principal']['email'] | Should -Be 'bob@example.com'
        $postCall[0].Body['delete'].Count | Should -Be 1
        $postCall[0].Body['delete'][0]['roleAssignmentId'] | Should -Be 'assignment-2'
    }

    It 'does not post unchanged role assignments and applies configured roles through app and repository endpoints' {
        $environmentId = '12345678-1234-1234-1234-1234567890ab'
        $appId = 'aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee'
        $repositoryId = 'bbbbbbbb-cccc-dddd-eeee-ffffffffffff'
        $alice = [pscustomobject]@{ Input = 'alice@example.com'; ObjectId = $null; Email = 'alice@example.com'; Principal = [ordered]@{ email = 'alice@example.com' } }
        $bob = [pscustomobject]@{ Input = 'bob@example.com'; ObjectId = $null; Email = 'bob@example.com'; Principal = [ordered]@{ email = 'bob@example.com' } }
        $script:cmrShareCalls = [System.Collections.Generic.List[object]]::new()
        $script:cmrExistingShares = @()
        Mock Invoke-CmrApi {
            $script:cmrShareCalls.Add([pscustomobject]@{ Method = $Method; Path = $Path; Body = $Body; Operation = $Operation })
            if ($Method -eq 'GET') {
                return @{ value = $script:cmrExistingShares }
            }
            if ($Method -eq 'POST') {
                return @{}
            }
            throw "Unexpected CMR API call $Method $Path"
        }

        $script:cmrExistingShares = @(
            @{ roleAssignmentId = 'one'; roleDefinitionName = 'MicrosoftAppReader'; principalObjectId = '11111111-1111-1111-1111-111111111111'; principalEmail = 'alice@example.com' }
        )
        $unchanged = Sync-CmrRoleAssignment `
            -EnvironmentId $environmentId `
            -ResourcePath "/appframework/apps/$appId" `
            -RoleName 'MicrosoftAppReader' `
            -Principals @($alice) `
            -Operation 'share app'
        $unchanged.Added | Should -Be 0
        $unchanged.Removed | Should -Be 0
        @($script:cmrShareCalls | Where-Object Method -eq 'POST').Count | Should -Be 0

        $script:cmrShareCalls.Clear()
        $script:cmrExistingShares = @()
        $plan = [pscustomobject]@{
            App        = [ordered]@{
                MicrosoftAppReader      = @($alice)
                MicrosoftAppContributor = @($bob)
            }
            Repository = [ordered]@{
                RepositoryContributor = @($bob)
            }
        }
        $result = Invoke-CmrAppRoleAssignment `
            -EnvironmentId $environmentId `
            -AppId $appId `
            -DeploymentMode 'source' `
            -RepositoryId $repositoryId `
            -RoleAssignmentPlan $plan
        $result.Added | Should -Be 3
        $result.Removed | Should -Be 0
        $postCalls = @($script:cmrShareCalls | Where-Object Method -eq 'POST')
        $postCalls.Count | Should -Be 3
        $appReaderPost = @($postCalls | Where-Object Path -eq "/appframework/apps/$appId/modifyRoleAssignments?api-version=1" | Where-Object { $_.Body['put'][0]['properties']['roleName'] -eq 'MicrosoftAppReader' })
        $appReaderPost.Count | Should -Be 1
        $appContributorPost = @($postCalls | Where-Object Path -eq "/appframework/apps/$appId/modifyRoleAssignments?api-version=1" | Where-Object { $_.Body['put'][0]['properties']['roleName'] -eq 'MicrosoftAppContributor' })
        $appContributorPost.Count | Should -Be 1
        $repoPost = @($postCalls | Where-Object Path -eq "/appframework/git/repositories/$repositoryId/modifyRoleAssignments?api-version=1")
        $repoPost.Count | Should -Be 1
        $repoPost[0].Body['put'][0]['properties']['roleName'] | Should -Be 'RepositoryContributor'
        $repoPost[0].Body['put'][0]['properties']['principal']['email'] | Should -Be 'bob@example.com'

        $script:cmrShareCalls.Clear()
        (Invoke-CmrAppRoleAssignment -EnvironmentId $environmentId -AppId $appId -DeploymentMode 'source' -RepositoryId $repositoryId -RoleAssignmentPlan @{}).Added | Should -Be 0
        $script:cmrShareCalls.Count | Should -Be 0

        { Invoke-CmrAppRoleAssignment -EnvironmentId $environmentId -AppId $appId -DeploymentMode 'artifact' -RoleAssignmentPlan ([pscustomobject]@{ App = [ordered]@{}; Repository = [ordered]@{ RepositoryContributor = @($bob) } }) } |
            Should -Throw '*repository role assignments require a source deployment target*'
        { Invoke-CmrAppRoleAssignment -EnvironmentId $environmentId -AppId $appId -DeploymentMode 'source' -RepositoryId '' -RoleAssignmentPlan ([pscustomobject]@{ App = [ordered]@{}; Repository = [ordered]@{ RepositoryContributor = @($bob) } }) } |
            Should -Throw '*require the target app repository ID*'
    }

    It 'rejects invalid role assignment responses, repeated pagination and invalid share plans' {
        $environmentId = '12345678-1234-1234-1234-1234567890ab'
        Mock Invoke-CmrApi { return @{ notValue = @() } }
        { Get-CmrRoleAssignment -EnvironmentId $environmentId -RoleAssignmentsPath '/appframework/apps/test/roleAssignments?api-version=1' -Operation 'share app' } |
            Should -Throw '*invalid role assignment list*'

        Mock Invoke-CmrApi { return @{ value = @('bad') } }
        { Get-CmrRoleAssignment -EnvironmentId $environmentId -RoleAssignmentsPath '/appframework/apps/test/roleAssignments?api-version=1' -Operation 'share app' } |
            Should -Throw '*invalid role assignment*'

        Mock Invoke-CmrApi {
            return @{
                value = @()
                nextLink = 'https://123456781234123412341234567890.ab.environment.api.powerplatform.com/appframework/apps/test/roleAssignments?api-version=1&$skiptoken=loop'
            }
        }
        { Get-CmrRoleAssignment -EnvironmentId $environmentId -RoleAssignmentsPath '/appframework/apps/test/roleAssignments?api-version=1' -Operation 'share app' } |
            Should -Throw '*repeated pagination link*'

        { Sync-CmrRoleAssignment -EnvironmentId $environmentId -ResourcePath '/appframework/apps/test' -RoleName 'MicrosoftAppReader' -Principals @('bad') -Operation 'share app' } |
            Should -Throw '*invalid principal*'
        { Invoke-CmrAppRoleAssignment -EnvironmentId $environmentId -AppId 'test' -DeploymentMode 'artifact' -RoleAssignmentPlan ([pscustomobject]@{ App = [ordered]@{ MicrosoftAppReader = @('bad') }; Repository = [ordered]@{} }) } |
            Should -Throw '*invalid principal*'
    }
}

Describe 'CMR app export and deployment' {
    It 'rejects duplicate resolved target display names across configured apps' {
        $artifactRoot = Join-Path $TestDrive 'duplicate-display-artifacts'
        $firstId = [guid]::NewGuid().ToString()
        $secondId = [guid]::NewGuid().ToString()
        $null = Write-CmrTestArtifact -ArtifactsPath $artifactRoot -AppId $firstId -TargetDisplayName 'Shared App'
        $null = Write-CmrTestArtifact -ArtifactsPath $artifactRoot -AppId $secondId -TargetDisplayName 'Shared App'
        $config = @{
            cmrApps        = @($firstId, $secondId)
            cmrCliVersion  = '1.2.0'
            cmrNodeVersion = '24.11.1'
        }
        { Assert-CmrAppUniqueTargetDisplayNames -Config $config -ArtifactsPath $artifactRoot } |
            Should -Throw "*Duplicate CMR display name 'Shared App'*"
        $uniqueRoot = Join-Path $TestDrive 'unique-display-artifacts'
        $null = Write-CmrTestArtifact -ArtifactsPath $uniqueRoot -AppId $firstId -TargetDisplayName 'First App'
        $null = Write-CmrTestArtifact -ArtifactsPath $uniqueRoot -AppId $secondId -TargetDisplayName 'Second App'
        { Assert-CmrAppUniqueTargetDisplayNames -Config $config -ArtifactsPath $uniqueRoot } | Should -Not -Throw
    }

    It 'exports platform-managed source without its nested Git metadata' {
        $sourceRoot = Join-Path $TestDrive 'source'
        $appId = [guid]::NewGuid().ToString()
        $environmentId = [guid]::NewGuid().ToString()
        $appPath = Join-Path $sourceRoot (Join-Path 'cmr-apps' $appId)
        Write-CmrTestProject -Path $appPath -AppId $appId -EnvironmentId $environmentId
        $expectedCloneUrl = 'https://example.environment.api.powerplatform.com/appframework/projects/3e9efc1a-2c67-4d5d-98e8-9f3156bc4e51/git/repositories/3e9efc1a-2c67-4d5d-98e8-9f3156bc4e52'
        $expectedRepositoryId = '3e9efc1a-2c67-4d5d-98e8-9f3156bc4e52'
        Mock Invoke-CmrApi {
            if ($Method -eq 'GET' -and $Path -match '^/appframework/apps\?api-version=1&permission=') {
                return @{
                    value = @(
                        @{ id = [guid]::NewGuid().ToString(); displayName = 'Other app' }
                        @{ id = $appId; displayName = 'Contacts' }
                    )
                }
            }
            if ($Method -eq 'GET' -and $Path -match '^/appframework/apps/[0-9a-f-]+\?api-version=1$') {
                return @{
                    id = [regex]::Match($Path, '^/appframework/apps/([0-9a-f-]+)\?').Groups[1].Value
                    repoType = 'Native'
                    displayName = 'Contacts'
                    cloneUrl = $expectedCloneUrl
                    repositoryId = $expectedRepositoryId
                    environmentId = $environmentId
                }
            }
            if ($Method -eq 'GET' -and $Path -eq "/appframework/apps/$appId/roleAssignments?api-version=1") {
                return @{ value = @(@{ roleDefinitionName = 'MicrosoftAppReader' }) }
            }
            if ($Method -eq 'GET' -and $Path -eq "/appframework/git/repositories/$expectedRepositoryId/roleAssignments?api-version=1") {
                return @{ value = @(@{ roleDefinitionName = 'RepositoryContributor' }) }
            }
            throw "Unexpected CMR API call $Method $Path"
        }
        Mock Get-PowerPlatformApiAccessToken { 'pipeline-access-token' }
        Mock Invoke-CmrGitCommand {
            if ($Arguments[0] -eq 'clone') {
                $clonePath = [string]$Arguments[3]
                New-Item -ItemType Directory -Path $clonePath -Force | Out-Null
                Write-CmrTestProject -Path $clonePath -AppId $appId -EnvironmentId $environmentId
                New-Item -ItemType Directory -Path (Join-Path $clonePath '.git') -Force | Out-Null
                Set-Content -LiteralPath (Join-Path $clonePath 'source.ts') -Value 'export const app = true'
                return @()
            }
            return @()
        }

        $savedEnvironmentId = $env:POWER_PLATFORM_ENVIRONMENT_ID
        try {
            $env:POWER_PLATFORM_ENVIRONMENT_ID = $environmentId
            Export-CmrApp -Config @{
                requiresDataverse = $false
                cmrApps = @(@{ key = $appId; sourceNamePattern = '^contacts$' })
                cmrCliVersion = '1.2.0'
                cmrNodeVersion = '24.11.1'
            } -SourceDirectory $sourceRoot
        }
        finally {
            $env:POWER_PLATFORM_ENVIRONMENT_ID = $savedEnvironmentId
        }

        Test-Path (Join-Path $appPath 'source.ts') | Should -BeTrue
        Test-Path (Join-Path $appPath '.git') | Should -BeFalse
        Should -Invoke Invoke-CmrGitCommand -Times 1 -Exactly -ParameterFilter {
            $Arguments[0] -eq 'clone' -and
            $GitAuthorizationUrl -eq $expectedCloneUrl -and
            $AccessToken -eq 'pipeline-access-token'
        }
        Should -Invoke Invoke-CmrApi -Times 1 -Exactly -ParameterFilter {
            $Method -eq 'GET' -and $Path -match '^/appframework/apps/[0-9a-f-]+\?api-version=1$'
        }
        $entry = @(Get-CmrAppEntry -Config @{ cmrApps = @(@{ key = $appId; sourceNamePattern = '^contacts$' }) } -BaseDirectory $sourceRoot)[0]
        $entry.SourceNamePattern | Should -Be '^contacts$'
    }

    It 'matches the source app by regex and rejects missing or ambiguous source matches' {
        $sourceRoot = Join-Path $TestDrive 'regex-source'
        New-Item -ItemType Directory -Path $sourceRoot -Force | Out-Null
        $environmentId = [guid]::NewGuid().ToString()
        $savedEnvironmentId = $env:POWER_PLATFORM_ENVIRONMENT_ID
        try {
            $env:POWER_PLATFORM_ENVIRONMENT_ID = $environmentId
            Mock Invoke-CmrApi {
                if ($Method -eq 'GET' -and $Path -match '^/appframework/apps\?api-version=1&permission=') {
                    return @{ value = @() }
                }
                throw "Unexpected CMR API call $Method $Path"
            }
            { Export-CmrApp -Config @{ requiresDataverse = $false; cmrApps = @(@{ key = 'contacts'; sourceNamePattern = '^Contacts$' }); cmrCliVersion = '1.2.0'; cmrNodeVersion = '24.11.1' } -SourceDirectory $sourceRoot } |
                Should -Throw "*No CMR source app for 'contacts' matches sourceNamePattern '^Contacts$'*"

            Mock Invoke-CmrApi {
                if ($Method -eq 'GET' -and $Path -match '^/appframework/apps\?api-version=1&permission=') {
                    return @{
                        value = @(
                            @{ id = [guid]::NewGuid().ToString(); displayName = 'Contacts' }
                            @{ id = [guid]::NewGuid().ToString(); displayName = 'Contacts (Legacy)' }
                        )
                    }
                }
                throw "Unexpected CMR API call $Method $Path"
            }
            { Export-CmrApp -Config @{ requiresDataverse = $false; cmrApps = @(@{ key = 'contacts'; sourceNamePattern = '^Contacts(?: \(Legacy\))?$' }); cmrCliVersion = '1.2.0'; cmrNodeVersion = '24.11.1' } -SourceDirectory $sourceRoot } |
                Should -Throw "*Multiple CMR source apps for 'contacts' match sourceNamePattern*"
        }
        finally {
            $env:POWER_PLATFORM_ENVIRONMENT_ID = $savedEnvironmentId
        }

        $appId = [guid]::NewGuid().ToString()
        $appPath = Join-Path $sourceRoot (Join-Path 'cmr-apps' 'contacts')
        $expectedCloneUrl = 'https://example.environment.api.powerplatform.com/appframework/projects/3e9efc1a-2c67-4d5d-98e8-9f3156bc4e51/git/repositories/3e9efc1a-2c67-4d5d-98e8-9f3156bc4e52'
        Mock Invoke-CmrApi {
            if ($Method -eq 'GET' -and $Path -match '^/appframework/apps\?api-version=1&permission=') {
                return @{
                    value = @(
                        @{ id = [guid]::NewGuid().ToString(); displayName = 'Other app' }
                        @{ id = $appId; displayName = 'Contacts (Legacy)' }
                    )
                }
            }
            if ($Method -eq 'GET' -and $Path -match '^/appframework/apps/[0-9a-f-]+\?api-version=1$') {
                return @{
                    id = $appId
                    repoType = 'Native'
                    displayName = 'Contacts (Legacy)'
                    cloneUrl = $expectedCloneUrl
                    repositoryId = '3e9efc1a-2c67-4d5d-98e8-9f3156bc4e52'
                    environmentId = $environmentId
                }
            }
            throw "Unexpected CMR API call $Method $Path"
        }
        Mock Get-PowerPlatformApiAccessToken { 'pipeline-access-token' }
        Mock Invoke-CmrGitCommand {
            $clonePath = [string]$Arguments[3]
            New-Item -ItemType Directory -Path $clonePath -Force | Out-Null
            Write-CmrTestProject -Path $clonePath -AppId $appId -EnvironmentId $environmentId -DisplayName 'Contacts (Legacy)'
            return @()
        }
        try {
            $env:POWER_PLATFORM_ENVIRONMENT_ID = $environmentId
            Export-CmrApp -Config @{
                requiresDataverse = $false
                cmrApps = @(@{ key = 'contacts'; sourceNamePattern = '^Contacts(?: \(Legacy\))?$' })
                cmrCliVersion = '1.2.0'
                cmrNodeVersion = '24.11.1'
            } -SourceDirectory $sourceRoot
        }
        finally {
            $env:POWER_PLATFORM_ENVIRONMENT_ID = $savedEnvironmentId
        }

        Test-Path (Join-Path $appPath 'ms.config.json') | Should -BeTrue
        (Get-Content -LiteralPath (Join-Path $appPath 'ms.config.json') -Raw | ConvertFrom-Json).appId | Should -Be $appId
    }

    It 'deploys a ZIP containing built assets and a target config without the CMR CLI' {
        $artifactRoot = Join-Path $TestDrive 'artifacts'
        $sourceAppId = [guid]::NewGuid().ToString()
        $null = Write-CmrTestArtifact -ArtifactsPath $artifactRoot -AppId $sourceAppId
        $targetAppId = [guid]::NewGuid().ToString()
        $environmentId = [guid]::NewGuid().ToString()
        $script:cmrDeployCalls = [System.Collections.Generic.List[object]]::new()
        $script:cmrZipEntries = @()
        $uploadedCommit = '0123456789abcdef0123456789abcdef01234567'

        Mock Invoke-CmrApi {
            $script:cmrDeployCalls.Add([pscustomobject]@{
                Method = $Method
                Path = $Path
                Body = $Body
                InFile = $InFile
                Operation = $Operation
            })
            if ($Method -eq 'GET' -and $Path -match '^/appframework/apps\?api-version=1&permission=') {
                return @{ value = @() }
            }
            if ($Method -eq 'POST' -and $Path -eq '/appframework/apps?api-version=1') {
                return @{
                    id = $targetAppId
                    displayName = 'Contacts (ALM4Dataverse)'
                    environmentId = $environmentId
                    repoType = 'ExternallyProvidedBuild'
                    cloneUrl = ''
                }
            }
            if ($Method -eq 'POST' -and $Path -eq "/appframework/apps/$targetAppId/uploadBuild?api-version=1") {
                $archive = [System.IO.Compression.ZipFile]::OpenRead([string]$InFile)
                try {
                    $script:cmrZipEntries = @($archive.Entries | ForEach-Object { $_.FullName })
                    $configEntry = $archive.GetEntry('ms.config.json')
                    $reader = [System.IO.StreamReader]::new($configEntry.Open())
                    try {
                        $script:cmrZipConfig = $reader.ReadToEnd() | ConvertFrom-Json
                    }
                    finally {
                        $reader.Dispose()
                    }
                }
                finally {
                    $archive.Dispose()
                }
                return @{ commitSha = $uploadedCommit }
            }
            if ($Method -eq 'POST' -and $Path -eq "/appframework/apps/$targetAppId/deploy?api-version=1") {
                return $null
            }
            throw "Unexpected CMR API call $Method $Path"
        }
        Mock Invoke-CmrCli { throw 'The CMR CLI must not run during deployment.' }

        $savedDataverseUrl = $env:DATAVERSE_URL
        $savedClientSecret = $env:AZURE_CLIENT_SECRET
        $connectionRefVariable = Get-CmrConnectionReferenceVariableName -AppKey $sourceAppId
        $savedConnectionRefs = [Environment]::GetEnvironmentVariable($connectionRefVariable)
        try {
            $env:DATAVERSE_URL = $null
            $env:AZURE_CLIENT_SECRET = $null
            [Environment]::SetEnvironmentVariable($connectionRefVariable, $null)
            Deploy-CmrApp -Config @{
                cmrApps = @(@{ key = $sourceAppId; displayName = 'Contacts (ALM4Dataverse)' })
                cmrCliVersion = '1.2.0'
                cmrNodeVersion = '24.11.1'
            } -ArtifactsPath $artifactRoot -EnvironmentContext @{ EnvironmentId = $environmentId }
        }
        finally {
            $env:DATAVERSE_URL = $savedDataverseUrl
            $env:AZURE_CLIENT_SECRET = $savedClientSecret
            [Environment]::SetEnvironmentVariable($connectionRefVariable, $savedConnectionRefs)
        }

        $script:cmrZipEntries | Should -Contain 'dist/index.html'
        $script:cmrZipEntries | Should -Contain 'ms.config.json'
        $script:cmrZipEntries | Should -Not -Contain 'package.json'
        $script:cmrZipConfig.appId | Should -Be $targetAppId
        $script:cmrZipConfig.environmentId | Should -Be $environmentId
        $script:cmrZipConfig.repoType | Should -Be 'none'
        $reference = $script:cmrZipConfig.connectionReferences.'11111111-2222-3333-4444-555555555555'
        $reference.id | Should -Be '/providers/Microsoft.PowerApps/apis/shared_commondataserviceforapps'
        $reference.displayName | Should -Be 'Microsoft Dataverse'
        $reference.authenticationType | Should -Be 'Oauth'
        $reference.dataSources | Should -Contain 'commondataserviceforapps'
        $reference.dataSources | Should -Contain 'contact'
        @($reference.PSObject.Properties.Name) | Should -Not -Contain 'sharedConnectionId'
        (@($reference.dataSets.PSObject.Properties.Name) -join ',') | Should -Be 'current'
        $reference.dataSets.current.dataSources.contact.tableName | Should -Be 'contacts'
        $deployCall = @($script:cmrDeployCalls | Where-Object { $_.Path -like '*/deploy?*' })[0]
        $deployCall.Body['commitSha'] | Should -Be $uploadedCommit
        Should -Invoke Invoke-CmrCli -Times 0 -Exactly
        Should -Invoke Invoke-CmrApi -Times 1 -Exactly -ParameterFilter {
            $Method -eq 'POST' -and $Path -like '*/uploadBuild?*'
        }
    }

    It 'resolves displayName placeholders per target environment and rejects missing values' {
        $artifactRoot = Join-Path $TestDrive 'artifacts-display-name'
        $sourceAppId = [guid]::NewGuid().ToString()
        $null = Write-CmrTestArtifact -ArtifactsPath $artifactRoot -AppId $sourceAppId -TargetDisplayName 'Contacts - $(CMR_DISPLAY_SUFFIX)'
        $targetAppId = [guid]::NewGuid().ToString()
        $environmentId = [guid]::NewGuid().ToString()
        $uploadedCommit = '0123456789abcdef0123456789abcdef01234567'
        $script:displayNameCreateCalls = [System.Collections.Generic.List[object]]::new()
        $script:displayNameZipConfig = $null

        Mock Invoke-CmrApi {
            if ($Method -eq 'GET' -and $Path -match '^/appframework/apps\?api-version=1&permission=') {
                return @{ value = @() }
            }
            if ($Method -eq 'POST' -and $Path -eq '/appframework/apps?api-version=1') {
                $script:displayNameCreateCalls.Add($Body)
                return @{
                    id = $targetAppId
                    displayName = [string]$Body['displayName']
                    environmentId = $environmentId
                    repoType = 'ExternallyProvidedBuild'
                    cloneUrl = ''
                }
            }
            if ($Method -eq 'POST' -and $Path -eq "/appframework/apps/$targetAppId/uploadBuild?api-version=1") {
                $archive = [System.IO.Compression.ZipFile]::OpenRead([string]$InFile)
                try {
                    $reader = [System.IO.StreamReader]::new($archive.GetEntry('ms.config.json').Open())
                    try {
                        $script:displayNameZipConfig = $reader.ReadToEnd() | ConvertFrom-Json
                    }
                    finally {
                        $reader.Dispose()
                    }
                }
                finally {
                    $archive.Dispose()
                }
                return @{ commitSha = $uploadedCommit }
            }
            if ($Method -eq 'POST' -and $Path -eq "/appframework/apps/$targetAppId/deploy?api-version=1") {
                return $null
            }
            throw "Unexpected CMR API call $Method $Path"
        }

        $savedDisplaySuffix = $env:CMR_DISPLAY_SUFFIX
        try {
            $env:CMR_DISPLAY_SUFFIX = 'TEST'
            Deploy-CmrApp -Config @{
                cmrApps = @(@{ key = $sourceAppId; displayName = 'Contacts - $(CMR_DISPLAY_SUFFIX)' })
                cmrCliVersion = '1.2.0'
                cmrNodeVersion = '24.11.1'
            } -ArtifactsPath $artifactRoot -EnvironmentContext @{ EnvironmentId = $environmentId }

            $script:displayNameCreateCalls.Count | Should -Be 1
            $script:displayNameCreateCalls[0]['displayName'] | Should -Be 'Contacts - TEST'
            $script:displayNameZipConfig.appDisplayName | Should -Be 'Contacts - TEST'

            $env:CMR_DISPLAY_SUFFIX = $null
            { Deploy-CmrApp -Config @{
                    cmrApps = @(@{ key = $sourceAppId; displayName = 'Contacts - $(CMR_DISPLAY_SUFFIX)' })
                    cmrCliVersion = '1.2.0'
                    cmrNodeVersion = '24.11.1'
                } -ArtifactsPath $artifactRoot -EnvironmentContext @{ EnvironmentId = $environmentId } } |
                Should -Throw "*Environment variable 'CMR_DISPLAY_SUFFIX' required by setting*is missing*"
        }
        finally {
            $env:CMR_DISPLAY_SUFFIX = $savedDisplaySuffix
        }
    }

    It 'applies environment-specific role assignments after a successful deployment' {
        $artifactRoot = Join-Path $TestDrive 'artifacts-role-assignments'
        $sourceAppId = [guid]::NewGuid().ToString()
        $null = Write-CmrTestArtifact -ArtifactsPath $artifactRoot -AppId $sourceAppId -ConnectionReferences @()
        $targetAppId = [guid]::NewGuid().ToString()
        $environmentId = [guid]::NewGuid().ToString()
        $uploadedCommit = '0123456789abcdef0123456789abcdef01234567'
        $script:cmrShareCalls = [System.Collections.Generic.List[object]]::new()
        $script:cmrShareDeployCalls = [System.Collections.Generic.List[object]]::new()

        Mock Invoke-CmrApi {
            if ($Path -like '*/roleAssignments?*' -or $Path -like '*/modifyRoleAssignments?*') {
                $script:cmrShareCalls.Add([pscustomobject]@{ Method = $Method; Path = $Path; Body = $Body; Operation = $Operation })
                if ($Method -eq 'GET') {
                    return @{ value = @() }
                }
                return @{}
            }
            $script:cmrShareDeployCalls.Add([pscustomobject]@{ Method = $Method; Path = $Path; Body = $Body })
            if ($Method -eq 'GET' -and $Path -match '^/appframework/apps\?api-version=1&permission=') {
                return @{ value = @() }
            }
            if ($Method -eq 'POST' -and $Path -eq '/appframework/apps?api-version=1') {
                return @{
                    id = $targetAppId
                    displayName = 'Contacts (ALM4Dataverse)'
                    environmentId = $environmentId
                    repoType = 'ExternallyProvidedBuild'
                    cloneUrl = ''
                }
            }
            if ($Method -eq 'POST' -and $Path -eq "/appframework/apps/$targetAppId/uploadBuild?api-version=1") {
                return @{ commitSha = $uploadedCommit }
            }
            if ($Method -eq 'POST' -and $Path -eq "/appframework/apps/$targetAppId/deploy?api-version=1") {
                return $null
            }
            throw "Unexpected CMR API call $Method $Path"
        }

        $savedPlaceholder = $env:ALM_TEST_DEPLOY_ADMINS
        $connectionRefVariable = Get-CmrConnectionReferenceVariableName -AppKey $sourceAppId
        $savedConnectionRefs = [Environment]::GetEnvironmentVariable($connectionRefVariable)
        try {
            [Environment]::SetEnvironmentVariable($connectionRefVariable, $null)
            $env:ALM_TEST_DEPLOY_ADMINS = '22222222-3333-4444-5555-666666666666'
            Deploy-CmrApp -Config @{
                cmrApps = @(@{
                        key               = $sourceAppId
                        displayName       = 'Contacts (ALM4Dataverse)'
                        roleAssignments   = @(
                            @{ role = 'MicrosoftAppReader'; principals = @('alice@example.com') }
                            @{ role = 'MicrosoftAppContributor'; principals = @('$(ALM_TEST_DEPLOY_ADMINS)') }
                        )
                    })
                cmrCliVersion = '1.2.0'
                cmrNodeVersion = '24.11.1'
            } -ArtifactsPath $artifactRoot -EnvironmentContext @{ EnvironmentId = $environmentId }
        }
        finally {
            $env:ALM_TEST_DEPLOY_ADMINS = $savedPlaceholder
            [Environment]::SetEnvironmentVariable($connectionRefVariable, $savedConnectionRefs)
        }

        $deployPost = @($script:cmrShareCalls | Where-Object Method -eq 'POST')
        $deployPost.Count | Should -Be 2
        $readerPost = @($deployPost | Where-Object { $_.Body['put'][0]['properties']['roleName'] -eq 'MicrosoftAppReader' })
        $readerPost.Count | Should -Be 1
        $readerPost[0].Path | Should -Be "/appframework/apps/$targetAppId/modifyRoleAssignments?api-version=1"
        $readerPost[0].Body['put'][0]['properties']['principal']['email'] | Should -Be 'alice@example.com'
        $contributorPost = @($deployPost | Where-Object { $_.Body['put'][0]['properties']['roleName'] -eq 'MicrosoftAppContributor' })
        $contributorPost.Count | Should -Be 1
        $contributorPost[0].Body['put'][0]['properties']['principal']['id'] | Should -Be '22222222-3333-4444-5555-666666666666'
        Should -Invoke Invoke-CmrApi -Times 2 -Exactly -ParameterFilter { $Method -eq 'GET' -and $Path -like '*/roleAssignments?*' }
    }

    It 'fails deployment before creating the target when a role assignment placeholder is missing' {
        $artifactRoot = Join-Path $TestDrive 'artifacts-role-assignments-missing'
        $sourceAppId = [guid]::NewGuid().ToString()
        $null = Write-CmrTestArtifact -ArtifactsPath $artifactRoot -AppId $sourceAppId -ConnectionReferences @()
        Mock Invoke-CmrApi { throw 'No CMR API call should occur.' }
        $savedPlaceholder = $env:ALM_TEST_DEPLOY_ADMINS
        try {
            $env:ALM_TEST_DEPLOY_ADMINS = $null
            { Deploy-CmrApp -Config @{
                    cmrApps = @(@{
                            key               = $sourceAppId
                            displayName       = 'Contacts (ALM4Dataverse)'
                            roleAssignments   = @(
                                @{ role = 'MicrosoftAppReader'; principals = @('$(ALM_TEST_DEPLOY_ADMINS)') }
                            )
                        })
                    cmrCliVersion = '1.2.0'
                    cmrNodeVersion = '24.11.1'
                } -ArtifactsPath $artifactRoot -EnvironmentContext @{ EnvironmentId = ([guid]::NewGuid().ToString()) } } |
                Should -Throw '*Environment variable ''ALM_TEST_DEPLOY_ADMINS'' required by setting*is missing*'
        }
        finally {
            $env:ALM_TEST_DEPLOY_ADMINS = $savedPlaceholder
        }
    }

    It 'rejects stale or invalid artifact connection metadata' {
        $artifactRoot = Join-Path $TestDrive 'artifacts-invalid-metadata'
        $sourceAppId = [guid]::NewGuid().ToString()
        $appPath = Write-CmrTestArtifact -ArtifactsPath $artifactRoot -AppId $sourceAppId
        $manifestPath = Join-Path $appPath 'cmr-app.json'
        $original = Get-Content -LiteralPath $manifestPath -Raw

        $manifest = $original | ConvertFrom-Json -AsHashtable
        $manifest['schemaVersion'] = 2
        $manifest | ConvertTo-Json -Depth 50 | Set-Content -LiteralPath $manifestPath
        { Read-CmrArtifactManifest -AppArtifactPath $appPath } | Should -Throw '*unsupported schema*'

        $manifest = $original | ConvertFrom-Json -AsHashtable
        $manifest['connectionReferences'] = 'contact'
        $manifest | ConvertTo-Json -Depth 50 | Set-Content -LiteralPath $manifestPath
        { Read-CmrArtifactManifest -AppArtifactPath $appPath } | Should -Throw '*invalid connectionReferences*'

        $manifest = $original | ConvertFrom-Json -AsHashtable
        $manifest['connectionReferences'] = @('not-an-entry')
        $manifest | ConvertTo-Json -Depth 50 | Set-Content -LiteralPath $manifestPath
        { Read-CmrArtifactManifest -AppArtifactPath $appPath } | Should -Throw '*invalid connection reference*'

        $manifest = $original | ConvertFrom-Json -AsHashtable
        $manifest['connectionReferences'][0]['name'] = ''
        $manifest | ConvertTo-Json -Depth 50 | Set-Content -LiteralPath $manifestPath
        { Read-CmrArtifactManifest -AppArtifactPath $appPath } | Should -Throw '*invalid or duplicate connection reference name*'

        $manifest = $original | ConvertFrom-Json -AsHashtable
        $manifest['connectionReferences'][0]['connectorId'] = 'bad id'
        $manifest | ConvertTo-Json -Depth 50 | Set-Content -LiteralPath $manifestPath
        { Read-CmrArtifactManifest -AppArtifactPath $appPath } | Should -Throw '*invalid connector identifier*'

        $manifest = $original | ConvertFrom-Json -AsHashtable
        $manifest['connectionReferences'][0]['usedSharedConnection'] = 'yes'
        $manifest | ConvertTo-Json -Depth 50 | Set-Content -LiteralPath $manifestPath
        { Read-CmrArtifactManifest -AppArtifactPath $appPath } | Should -Throw '*invalid shared connection metadata*'

        $manifest = $original | ConvertFrom-Json -AsHashtable
        $manifest['connectionReferences'][0]['connectionReference'] = 'bad'
        $manifest | ConvertTo-Json -Depth 50 | Set-Content -LiteralPath $manifestPath
        { Read-CmrArtifactManifest -AppArtifactPath $appPath } | Should -Throw '*invalid connection reference details*'

        $manifest = $original | ConvertFrom-Json -AsHashtable
        $manifest['connectionReferences'][0]['connectionReference']['id'] = 'invalid'
        $manifest | ConvertTo-Json -Depth 50 | Set-Content -LiteralPath $manifestPath
        { Read-CmrArtifactManifest -AppArtifactPath $appPath } | Should -Throw '*invalid connector identifier*'

        $manifest = $original | ConvertFrom-Json -AsHashtable
        $manifest['connectionReferences'][0]['connectionReference']['displayName'] = ''
        $manifest | ConvertTo-Json -Depth 50 | Set-Content -LiteralPath $manifestPath
        { Read-CmrArtifactManifest -AppArtifactPath $appPath } | Should -Throw '*has no displayName*'

        $manifest = $original | ConvertFrom-Json -AsHashtable
        $manifest['connectionReferences'][0]['connectionReference']['dataSources'] = @('')
        $manifest | ConvertTo-Json -Depth 50 | Set-Content -LiteralPath $manifestPath
        { Read-CmrArtifactManifest -AppArtifactPath $appPath } | Should -Throw '*invalid dataSources metadata*'

        $manifest = $original | ConvertFrom-Json -AsHashtable
        $manifest['connectionReferences'][0]['connectionReference']['dataSets'] = 'bad'
        $manifest | ConvertTo-Json -Depth 50 | Set-Content -LiteralPath $manifestPath
        { Read-CmrArtifactManifest -AppArtifactPath $appPath } | Should -Throw '*invalid dataSets metadata*'

        $manifest = $original | ConvertFrom-Json -AsHashtable
        $manifest['connectionReferences'][0]['connectionReference']['authenticationType'] = 5
        $manifest | ConvertTo-Json -Depth 50 | Set-Content -LiteralPath $manifestPath
        { Read-CmrArtifactManifest -AppArtifactPath $appPath } | Should -Throw '*invalid authenticationType*'

        $manifest = $original | ConvertFrom-Json -AsHashtable
        $manifest['connectionReferences'][0]['connectorId'] = 'shared_office365'
        $manifest | ConvertTo-Json -Depth 50 | Set-Content -LiteralPath $manifestPath
        { Read-CmrArtifactManifest -AppArtifactPath $appPath } | Should -Throw '*does not match its connector identifier*'

        $manifest = $original | ConvertFrom-Json -AsHashtable
        $duplicateReference = $manifest['connectionReferences'][0].Clone()
        $manifest['connectionReferences'] = @($manifest['connectionReferences'][0], $duplicateReference)
        $manifest | ConvertTo-Json -Depth 50 | Set-Content -LiteralPath $manifestPath
        { Read-CmrArtifactManifest -AppArtifactPath $appPath } | Should -Throw '*invalid or duplicate connection reference name*'
    }

    It 'rejects an artifact built for a different cloud than the configuration' {
        $artifactRoot = Join-Path $TestDrive 'artifacts-cloud-mismatch'
        $sourceAppId = [guid]::NewGuid().ToString()
        $null = Write-CmrTestArtifact -ArtifactsPath $artifactRoot -AppId $sourceAppId -Cloud 'test'
        Mock Invoke-CmrApi { throw 'The CMR API must not run for a mismatched artifact cloud.' }

        {
            Deploy-CmrApp -Config @{
                cmrApps = @(@{ key = $sourceAppId; displayName = 'Contacts (ALM4Dataverse)' })
                cmrCliVersion = '1.2.0'
                cmrNodeVersion = '24.11.1'
                cloud = 'public'
            } -ArtifactsPath $artifactRoot -EnvironmentContext @{ EnvironmentId = [guid]::NewGuid().ToString() }
        } | Should -Throw '*was built for cloud ''test'' but the configuration selects ''public''*'

        Should -Invoke Invoke-CmrApi -Times 0 -Exactly
    }

    It 'rejects an artifact built for a different deployment mode than the configuration' {
        $artifactRoot = Join-Path $TestDrive 'artifacts-mode-mismatch'
        $sourceAppId = [guid]::NewGuid().ToString()
        $null = Write-CmrTestArtifact -ArtifactsPath $artifactRoot -AppId $sourceAppId -DeploymentMode 'artifact'
        Mock Invoke-CmrApi { throw 'The CMR API must not run for a mismatched artifact deployment mode.' }

        {
            Deploy-CmrApp -Config @{
                cmrApps = @(@{ key = $sourceAppId; displayName = 'Contacts (ALM4Dataverse)'; deploymentMode = 'source' })
                cmrCliVersion = '1.2.0'
                cmrNodeVersion = '24.11.1'
            } -ArtifactsPath $artifactRoot -EnvironmentContext @{ EnvironmentId = [guid]::NewGuid().ToString() }
        } | Should -Throw "*Configured deploymentMode 'source'*does not match the built artifact 'artifact'*rebuild*"

        Should -Invoke Invoke-CmrApi -Times 0 -Exactly
    }

    It 'deploys source through the target managed Git repository without an artifact' {
        $artifactRoot = Join-Path $TestDrive 'artifacts'
        $sourceAppId = [guid]::NewGuid().ToString()
        $null = Write-CmrTestArtifact -ArtifactsPath $artifactRoot -AppId $sourceAppId -DeploymentMode 'source' -ConnectionReferences @()
        $targetAppId = [guid]::NewGuid().ToString()
        $projectId = [guid]::NewGuid().ToString()
        $repositoryId = [guid]::NewGuid().ToString()
        $environmentId = [guid]::NewGuid().ToString()
        $cloneUrl = 'https://target.environment.api.powerplatform.com/appframework/projects/11111111-2222-3333-4444-555555555555/git/repositories/66666666-7777-8888-9999-000000000000'
        $commitSha = '0123456789abcdef0123456789abcdef01234567'
        $script:cmrDeployCalls = [System.Collections.Generic.List[object]]::new()
        $script:cmrGitCalls = [System.Collections.Generic.List[object]]::new()

        Mock Invoke-CmrApi {
            $script:cmrDeployCalls.Add([pscustomobject]@{
                Method = $Method
                Path = $Path
                Body = $Body
            })
            if ($Method -eq 'GET' -and $Path -match '^/appframework/apps\?api-version=1&permission=') {
                return @{ value = @() }
            }
            if ($Method -eq 'POST' -and $Path -eq '/managedprojects/projects?api-version=1') {
                return @{
                    projectId = $projectId
                    repositoryId = $repositoryId
                    cloneUrl = $cloneUrl
                    repoType = 'Native'
                    environmentId = $environmentId
                }
            }
            if ($Method -eq 'POST' -and $Path -eq '/appframework/apps?api-version=1') {
                return @{
                    id = $targetAppId
                    displayName = 'Contacts (ALM4Dataverse)'
                    environmentId = $environmentId
                    repoType = 'Native'
                    cloneUrl = $cloneUrl
                    projectId = $projectId
                    repositoryId = $repositoryId
                }
            }
            if ($Method -eq 'POST' -and $Path -eq "/appframework/apps/$targetAppId/build?api-version=1") {
                return $null
            }
            if ($Method -eq 'GET' -and $Path -eq "/appframework/apps/$targetAppId/commitBuildOperations/${commitSha}?api-version=1") {
                return @{ status = 'Succeeded' }
            }
            if ($Method -eq 'POST' -and $Path -eq "/appframework/apps/$targetAppId/deploy?api-version=1") {
                return $null
            }
            throw "Unexpected CMR API call $Method $Path"
        }
        Mock Invoke-CmrGitCommand {
            $script:cmrGitCalls.Add([pscustomobject]@{
                Arguments = @($Arguments)
                GitAuthorizationUrl = $GitAuthorizationUrl
                AccessToken = $AccessToken
            })
            if ($Arguments[0] -eq 'clone') {
                $clonePath = [string]$Arguments[3]
                New-Item -ItemType Directory -Path (Join-Path $clonePath '.git') -Force | Out-Null
                return @()
            }
            if ($Arguments[0] -eq 'status') { return ' M src/main.ts' }
            if ($Arguments[0] -eq 'branch') { return 'main' }
            if ($Arguments[0] -eq 'rev-parse') { return $commitSha }
            return @()
        }
        Mock Get-PowerPlatformApiAccessToken { 'pipeline-access-token' }

        Deploy-CmrApp -Config @{
            cmrApps = @(@{ key = $sourceAppId; deploymentMode = 'source' })
            cmrCliVersion = '1.2.0'
            cmrNodeVersion = '24.11.1'
        } -ArtifactsPath $artifactRoot -EnvironmentContext @{ EnvironmentId = $environmentId }

        $projectCall = @($script:cmrDeployCalls | Where-Object { $_.Path -eq '/managedprojects/projects?api-version=1' })[0]
        $projectCall.Body['displayName'] | Should -Be 'Contacts (ALM4Dataverse)'
        $appCreateCall = @($script:cmrDeployCalls | Where-Object { $_.Path -eq '/appframework/apps?api-version=1' })[0]
        $appCreateCall.Body['projectId'] | Should -Be $projectId
        $appCreateCall.Body['repositoryId'] | Should -Be $repositoryId
        $deployCall = @($script:cmrDeployCalls | Where-Object { $_.Path -eq "/appframework/apps/$targetAppId/deploy?api-version=1" })[0]
        $deployCall.Body['commitSha'] | Should -Be $commitSha
        $pushCall = @($script:cmrGitCalls | Where-Object { $_.Arguments[0] -eq 'push' })[0]
        $pushCall.Arguments | Should -Contain $cloneUrl
        $pushCall.GitAuthorizationUrl | Should -Be $cloneUrl
        $pushCall.AccessToken | Should -Be 'pipeline-access-token'
        Should -Invoke Invoke-CmrApi -Times 1 -Exactly -ParameterFilter { $Method -eq 'POST' -and $Path -eq "/appframework/apps/$targetAppId/build?api-version=1" }
        Should -Invoke Invoke-CmrApi -Times 1 -Exactly -ParameterFilter { $Method -eq 'POST' -and $Path -eq "/appframework/apps/$targetAppId/deploy?api-version=1" }
    }

    It 'reports the target environment policy when external artifact deployment is disabled' {
        $artifactRoot = Join-Path $TestDrive 'artifacts'
        $sourceAppId = [guid]::NewGuid().ToString()
        $null = Write-CmrTestArtifact -ArtifactsPath $artifactRoot -AppId $sourceAppId -ConnectionReferences @()
        $environmentId = [guid]::NewGuid().ToString()
        $targetAppId = [guid]::NewGuid().ToString()

        Mock Invoke-CmrApi {
            if ($Method -eq 'GET' -and $Path -match '^/appframework/apps\?api-version=1&permission=') {
                return @{ value = @() }
            }
            if ($Method -eq 'POST' -and $Path -eq '/appframework/apps?api-version=1') {
                return @{
                    id = $targetAppId
                    displayName = 'Contacts (ALM4Dataverse)'
                    environmentId = $environmentId
                    repoType = 'ExternallyProvidedBuild'
                    cloneUrl = ''
                }
            }
            if ($Method -eq 'POST' -and $Path -eq "/appframework/apps/$targetAppId/uploadBuild?api-version=1") {
                throw "CMR API operation 'upload build' failed with HTTP 403. ExternalArtifactDeploymentDisabled: External artifact deployment is not enabled for this environment."
            }
            throw "Unexpected CMR API call $Method $Path"
        }

        {
            Deploy-CmrApp -Config @{
                cmrApps = @($sourceAppId)
                cmrCliVersion = '1.2.0'
                cmrNodeVersion = '24.11.1'
            } -ArtifactsPath $artifactRoot -EnvironmentContext @{ EnvironmentId = $environmentId }
        } | Should -Throw '*Enable that environment setting*'
    }
}

Describe 'CMR per-environment app configuration overrides' {
    It 'validates and records overrides, app settings and configuration files in the build manifest' {
        $sourceRoot = Join-Path $TestDrive 'override-build-source'
        $artifactRoot = Join-Path $TestDrive 'override-build-artifacts'
        $appId = [guid]::NewGuid().ToString()
        $environmentId = [guid]::NewGuid().ToString()
        $appPath = Join-Path $sourceRoot (Join-Path 'cmr-apps' $appId)
        New-Item -ItemType Directory -Path $artifactRoot -Force | Out-Null
        Write-CmrTestProject -Path $appPath -AppId $appId -EnvironmentId $environmentId
        $configPath = Join-Path $appPath 'ms.config.json'
        $appConfig = Get-Content -LiteralPath $configPath -Raw | ConvertFrom-Json -AsHashtable
        $appConfig['appSettings'] = @{ showHeader = $true; nested = @{ a = 1 } }
        $appConfig['iconPath'] = 'public/icon.png'
        $appConfig | ConvertTo-Json -Depth 20 | Set-Content -LiteralPath $configPath
        New-Item -ItemType Directory -Path (Join-Path $appPath 'public'), (Join-Path $appPath 'dist') -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $appPath 'public/appsettings.json') -Value '{"api":"$(CMR_API_URL)"}'

        Mock Invoke-CmrNpmCommand {}
        Mock Invoke-CmrCli {
            $buildPath = Join-Path $WorkingDirectory 'dist'
            New-Item -ItemType Directory -Path $buildPath -Force | Out-Null
            Set-Content -LiteralPath (Join-Path $buildPath 'index.html') -Value '<html>built</html>'
            Set-Content -LiteralPath (Join-Path $buildPath 'appsettings.json') -Value '{"api":"$(CMR_API_URL)"}'
            '{}'
        }

        $overrideConfig = @{
            key               = $appId
            deploymentMode    = 'artifact'
            connectionReferenceOverrides = @{
                '11111111-2222-3333-4444-555555555555' = @{
                    authenticationType = '$(CMR_AUTH_TYPE)'
                    allowedActions     = @('get')
                    dataSets           = @{
                        current = @{
                            datasetName = '$(CMR_DATASET)'
                            dataSources = @{
                                contact = @{ tableName = '$(CMR_CONTACT_TABLE)' }
                            }
                        }
                    }
                }
            }
            appSettings       = @{
                showHeader = '$(CMR_SHOW_HEADER)'
                nested     = @{ b = '$(CMR_NESTED)' }
            }
            configurationFiles = @(@{ path = 'public/appsettings.json'; buildPath = 'appsettings.json' })
        }
        Build-CmrApp -Config @{
            cmrApps        = @($overrideConfig)
            cmrCliVersion  = '1.2.0'
            cmrNodeVersion = '24.11.1'
        } -SourceDirectory $sourceRoot -ArtifactStagingDirectory $artifactRoot

        $manifestPath = Join-Path (Join-Path $artifactRoot (Join-Path 'cmr-apps' $appId)) 'cmr-app.json'
        $manifest = Get-Content -LiteralPath $manifestPath -Raw | ConvertFrom-Json -AsHashtable
        $manifest['schemaVersion'] | Should -Be 4
        $manifest['iconPath'] | Should -Be 'public/icon.png'
        $manifest['appSettings']['showHeader'] | Should -BeTrue
        $manifest['appSettings']['nested']['a'] | Should -Be 1
        $manifest['appSettingsOverrides']['showHeader'] | Should -Be '$(CMR_SHOW_HEADER)'
        $manifest['connectionReferenceOverrides']['11111111-2222-3333-4444-555555555555']['dataSets']['current']['datasetName'] | Should -Be '$(CMR_DATASET)'
        @($manifest['configurationFiles']).Count | Should -Be 1
        $manifest['configurationFiles'][0]['path'] | Should -Be 'public/appsettings.json'
        $manifest['configurationFiles'][0]['buildPath'] | Should -Be 'appsettings.json'

        $badOverrideConfig = @{
            key            = $appId
            deploymentMode = 'artifact'
            connectionReferenceOverrides = @{
                '11111111-2222-3333-4444-555555555555' = @{ id = '/providers/Microsoft.PowerApps/apis/shared_sql' }
            }
        }
        { Build-CmrApp -Config @{ cmrApps = @($badOverrideConfig); cmrCliVersion = '1.2.0'; cmrNodeVersion = '24.11.1' } -SourceDirectory $sourceRoot -ArtifactStagingDirectory $artifactRoot } |
            Should -Throw "*cannot override field 'id'*Connector identity fields*"

        $missingFileConfig = @{
            key                = $appId
            deploymentMode     = 'artifact'
            configurationFiles = @(@{ path = 'public/appsettings.json'; buildPath = 'missing.json' })
        }
        { Build-CmrApp -Config @{ cmrApps = @($missingFileConfig); cmrCliVersion = '1.2.0'; cmrNodeVersion = '24.11.1' } -SourceDirectory $sourceRoot -ArtifactStagingDirectory $artifactRoot } |
            Should -Throw "*configurationFiles build path 'missing.json' does not exist in the build output*"

        $sourceBuildPathConfig = @{
            key                = $appId
            deploymentMode     = 'source'
            configurationFiles = @('dist/appsettings.json')
        }
        { Build-CmrApp -Config @{ cmrApps = @($sourceBuildPathConfig); cmrCliVersion = '1.2.0'; cmrNodeVersion = '24.11.1' } -SourceDirectory $sourceRoot -ArtifactStagingDirectory $artifactRoot } |
            Should -Throw "*configurationFiles source path 'dist/appsettings.json' is inside the source app's build output*"
    }

    It 'applies resolved metadata and appSettings overrides while preserving fixed connector identity' {
        $manifest = @{
            schema = ''
            buildCommand = 'npm run build'
            buildEntryPoint = 'index.html'
            buildPath = 'dist'
            cloud = 'public'
            version = '0.0'
            iconPath = 'public/icon.png'
            appSettings = @{ showHeader = $true; nested = @{ a = 1 } }
            connectionReferences = @(
                @{
                    name = 'ref-dataverse'
                    connectorId = 'shared_commondataserviceforapps'
                    usedSharedConnection = $false
                    connectionReference = @{
                        id = '/providers/Microsoft.PowerApps/apis/shared_commondataserviceforapps'
                        displayName = 'Microsoft Dataverse'
                        dataSources = @('commondataserviceforapps', 'contact')
                        authenticationType = 'Oauth'
                        dataSets = @{
                            current = @{
                                dataSources = @{
                                    contact = @{ tableName = 'contacts'; allowedActions = @('get') }
                                }
                            }
                        }
                    }
                }
            )
        }
        $arguments = @{
            Manifest = $manifest
            TargetDisplayName = 'Contacts'
            AppId = 'aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee'
            EnvironmentId = '12345678-1234-1234-1234-1234567890ab'
            DeploymentMode = 'artifact'
            AppKey = 'contacts'
            ConnectionReferenceMetadataOverrides = @{
                'ref-dataverse' = @{
                    authenticationType = 'ServicePrincipalOauth'
                    dataSets = @{
                        current = @{
                            datasetName = 'target-dataset'
                            dataSources = @{
                                contact = @{ tableName = 'contacts_test'; allowedActions = @('get', 'post') }
                            }
                        }
                    }
                }
            }
            AppSettingsOverrides = @{
                showHeader = $false
                nested = @{ b = 2 }
            }
        }
        $config = Get-CmrTargetProjectConfig @arguments
        $config['appSettings']['showHeader'] | Should -BeFalse
        $config['appSettings']['nested']['a'] | Should -Be 1
        $config['appSettings']['nested']['b'] | Should -Be 2
        $config['iconPath'] | Should -Be 'public/icon.png'
        $reference = $config['connectionReferences']['ref-dataverse']
        $reference['id'] | Should -Be '/providers/Microsoft.PowerApps/apis/shared_commondataserviceforapps'
        $reference['displayName'] | Should -Be 'Microsoft Dataverse'
        $reference['dataSources'] | Should -Contain 'contact'
        $reference['authenticationType'] | Should -Be 'ServicePrincipalOauth'
        $reference['dataSets']['target-dataset']['dataSources']['contact']['tableName'] | Should -Be 'contacts_test'
        $reference['dataSets']['target-dataset']['dataSources']['contact']['allowedActions'] | Should -Contain 'post'

        { Get-CmrTargetProjectConfig @arguments -ConnectionReferenceMetadataOverrides @{ 'ref-dataverse' = @{ id = '/changed' } } } |
            Should -Throw "*cannot override field 'id'*"
        { Get-CmrTargetProjectConfig @arguments -ConnectionReferenceMetadataOverrides @{ 'missing-ref' = @{ authenticationType = 'Oauth' } } } |
            Should -Throw '*references connection reference ''missing-ref'', which is not present in the built artifact*'
        { Get-CmrTargetProjectConfig @arguments -ConnectionReferenceMetadataOverrides @{ 'ref-dataverse' = @{ dataSets = @{ missing = @{ dataSources = @{} } } } } } |
            Should -Throw '*overrides dataset ''missing'', which is not present in the exported source metadata*'
        { Get-CmrTargetProjectConfig @arguments -ConnectionReferenceMetadataOverrides @{ 'ref-dataverse' = @{ dataSets = @{ current = @{ dataSources = @{ contact = @{ missingField = 'x' } } } } } } } |
            Should -Throw "*cannot override field 'missingField'*not present in the exported source metadata*"

        $numericManifest = @{
            schema = ''
            buildCommand = 'npm run build'
            buildEntryPoint = 'index.html'
            buildPath = 'dist'
            cloud = 'public'
            version = '0.0'
            appSettings = @{ count = 1; ratio = 1.5 }
            connectionReferences = @()
        }
        $numericConfig = Get-CmrTargetProjectConfig -Manifest $numericManifest -TargetDisplayName 'Contacts' -AppId 'a' -EnvironmentId 'b' -DeploymentMode 'artifact' -AppSettingsOverrides @{ count = '2'; ratio = '2.5' }
        $numericConfig['appSettings']['count'] | Should -Be 2
        $numericConfig['appSettings']['ratio'] | Should -Be 2.5
        { Get-CmrTargetProjectConfig -Manifest $numericManifest -TargetDisplayName 'Contacts' -AppId 'a' -EnvironmentId 'b' -DeploymentMode 'artifact' -AppSettingsOverrides @{ count = '1.5' } } |
            Should -Throw "*appSettings 'count' override must resolve to an integer*"
    }

    It 'resolves metadata overrides, app settings and configuration files during artifact deployment' {
        $artifactRoot = Join-Path $TestDrive 'override-deploy-artifacts'
        $sourceAppId = [guid]::NewGuid().ToString()
        $appPath = Write-CmrTestArtifact -ArtifactsPath $artifactRoot -AppId $sourceAppId
        Set-Content -LiteralPath (Join-Path $appPath 'dist/settings.json') -Value '{"api":"$(CMR_API_URL)","table":"$(CMR_TEST_TABLE)"}'
        $manifestPath = Join-Path $appPath 'cmr-app.json'
        $manifest = Get-Content -LiteralPath $manifestPath -Raw | ConvertFrom-Json -AsHashtable
        $manifest['appSettings'] = @{ showHeader = $true }
        $manifest['appSettingsOverrides'] = @{ showHeader = '$(CMR_SHOW_HEADER)' }
        $manifest['connectionReferenceOverrides'] = @{
            '11111111-2222-3333-4444-555555555555' = @{
                dataSets = @{
                    current = @{
                        dataSources = @{ contact = @{ tableName = '$(CMR_TEST_TABLE)' } }
                    }
                }
            }
        }
        $manifest['configurationFiles'] = @(@{ path = 'public/settings.json'; buildPath = 'settings.json' })
        $manifest | ConvertTo-Json -Depth 50 | Set-Content -LiteralPath $manifestPath

        $targetAppId = [guid]::NewGuid().ToString()
        $environmentId = [guid]::NewGuid().ToString()
        $uploadedCommit = '0123456789abcdef0123456789abcdef01234567'
        $script:overrideDeployCalls = [System.Collections.Generic.List[object]]::new()
        $script:overrideZipSettings = $null
        $script:overrideZipConfig = $null
        Mock Invoke-CmrApi {
            $script:overrideDeployCalls.Add([pscustomobject]@{ Method = $Method; Path = $Path })
            if ($Method -eq 'GET' -and $Path -match '^/appframework/apps\?api-version=1&permission=') { return @{ value = @() } }
            if ($Method -eq 'POST' -and $Path -eq '/appframework/apps?api-version=1') {
                return @{ id = $targetAppId; displayName = 'Contacts (ALM4Dataverse)'; environmentId = $environmentId; repoType = 'ExternallyProvidedBuild'; cloneUrl = '' }
            }
            if ($Method -eq 'POST' -and $Path -eq "/appframework/apps/$targetAppId/uploadBuild?api-version=1") {
                $archive = [System.IO.Compression.ZipFile]::OpenRead([string]$InFile)
                try {
                    $configEntry = $archive.GetEntry('ms.config.json')
                    $reader = [System.IO.StreamReader]::new($configEntry.Open())
                    try { $script:overrideZipConfig = $reader.ReadToEnd() | ConvertFrom-Json } finally { $reader.Dispose() }
                    $settingsEntry = $archive.GetEntry('dist/settings.json')
                    $reader = [System.IO.StreamReader]::new($settingsEntry.Open())
                    try { $script:overrideZipSettings = $reader.ReadToEnd() } finally { $reader.Dispose() }
                }
                finally { $archive.Dispose() }
                return @{ commitSha = $uploadedCommit }
            }
            if ($Method -eq 'POST' -and $Path -eq "/appframework/apps/$targetAppId/deploy?api-version=1") { return $null }
            throw "Unexpected CMR API call $Method $Path"
        }

        $savedApiUrl = $env:CMR_API_URL
        $savedTable = $env:CMR_TEST_TABLE
        $savedShow = $env:CMR_SHOW_HEADER
        try {
            $env:CMR_API_URL = 'https://test.example/api'
            $env:CMR_TEST_TABLE = 'contacts_test'
            $env:CMR_SHOW_HEADER = 'false'
            $overrideEntry = @{
                key               = $sourceAppId
                displayName       = 'Contacts (ALM4Dataverse)'
                connectionReferenceOverrides = @{
                    '11111111-2222-3333-4444-555555555555' = @{
                        dataSets = @{ current = @{ dataSources = @{ contact = @{ tableName = '$(CMR_TEST_TABLE)' } } } }
                    }
                }
                appSettings       = @{ showHeader = '$(CMR_SHOW_HEADER)' }
                configurationFiles = @(@{ path = 'public/settings.json'; buildPath = 'settings.json' })
            }
            Deploy-CmrApp -Config @{
                cmrApps = @($overrideEntry)
                cmrCliVersion = '1.2.0'
                cmrNodeVersion = '24.11.1'
            } -ArtifactsPath $artifactRoot -EnvironmentContext @{ EnvironmentId = $environmentId }
        }
        finally {
            $env:CMR_API_URL = $savedApiUrl
            $env:CMR_TEST_TABLE = $savedTable
            $env:CMR_SHOW_HEADER = $savedShow
        }

        $script:overrideZipConfig.appSettings.showHeader | Should -BeFalse
        $script:overrideZipConfig.connectionReferences.'11111111-2222-3333-4444-555555555555'.dataSets.current.dataSources.contact.tableName | Should -Be 'contacts_test'
        $script:overrideZipSettings | ConvertFrom-Json | ForEach-Object { $_.api | Should -Be 'https://test.example/api'; $_.table | Should -Be 'contacts_test' }
    }

    It 'fails before creating the target when an override placeholder is missing or configuration changed' {
        $artifactRoot = Join-Path $TestDrive 'override-failure-artifacts'
        $sourceAppId = [guid]::NewGuid().ToString()
        $appPath = Write-CmrTestArtifact -ArtifactsPath $artifactRoot -AppId $sourceAppId
        $manifestPath = Join-Path $appPath 'cmr-app.json'
        $manifest = Get-Content -LiteralPath $manifestPath -Raw | ConvertFrom-Json -AsHashtable
        $manifest['connectionReferenceOverrides'] = @{
            '11111111-2222-3333-4444-555555555555' = @{
                dataSets = @{ current = @{ dataSources = @{ contact = @{ tableName = '$(CMR_MISSING_TABLE)' } } } }
            }
        }
        $manifest | ConvertTo-Json -Depth 50 | Set-Content -LiteralPath $manifestPath
        $script:overrideFailureCalls = 0
        Mock Invoke-CmrApi { $script:overrideFailureCalls++; throw 'Should not call CMR API.' }

        $savedMissingTable = $env:CMR_MISSING_TABLE
        try {
            $env:CMR_MISSING_TABLE = $null
            $entry = @{
                key            = $sourceAppId
                displayName    = 'Contacts (ALM4Dataverse)'
                connectionReferenceOverrides = @{
                    '11111111-2222-3333-4444-555555555555' = @{
                        dataSets = @{ current = @{ dataSources = @{ contact = @{ tableName = '$(CMR_MISSING_TABLE)' } } } }
                    }
                }
            }
            { Deploy-CmrApp -Config @{ cmrApps = @($entry); cmrCliVersion = '1.2.0'; cmrNodeVersion = '24.11.1' } -ArtifactsPath $artifactRoot -EnvironmentContext @{ EnvironmentId = [guid]::NewGuid().ToString() } } |
                Should -Throw "*Environment variable 'CMR_MISSING_TABLE' required*"
            $script:overrideFailureCalls | Should -Be 0

            $changedEntry = @{
                key            = $sourceAppId
                displayName    = 'Contacts (ALM4Dataverse)'
                connectionReferenceOverrides = @{
                    '11111111-2222-3333-4444-555555555555' = @{ authenticationType = 'Oauth' }
                }
            }
            { Deploy-CmrApp -Config @{ cmrApps = @($changedEntry); cmrCliVersion = '1.2.0'; cmrNodeVersion = '24.11.1' } -ArtifactsPath $artifactRoot -EnvironmentContext @{ EnvironmentId = [guid]::NewGuid().ToString() } } |
                Should -Throw '*Configured connectionReferenceOverrides*does not match the built artifact*'
        }
        finally {
            $env:CMR_MISSING_TABLE = $savedMissingTable
        }
    }

    It 'resolves configuration files and metadata overrides in source deployment mode' {
        $artifactRoot = Join-Path $TestDrive 'override-source-artifacts'
        $sourceAppId = [guid]::NewGuid().ToString()
        $appPath = Write-CmrTestArtifact -ArtifactsPath $artifactRoot -AppId $sourceAppId -DeploymentMode 'source'
        New-Item -ItemType Directory -Path (Join-Path $appPath 'source/public') -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $appPath 'source/public/settings.json') -Value '{"api":"$(CMR_API_URL)","table":"$(CMR_TEST_TABLE)"}'
        $manifestPath = Join-Path $appPath 'cmr-app.json'
        $manifest = Get-Content -LiteralPath $manifestPath -Raw | ConvertFrom-Json -AsHashtable
        $manifest['appSettings'] = @{ showHeader = $true }
        $manifest['appSettingsOverrides'] = @{ showHeader = '$(CMR_SHOW_HEADER)' }
        $manifest['connectionReferenceOverrides'] = @{
            '11111111-2222-3333-4444-555555555555' = @{
                dataSets = @{ current = @{ dataSources = @{ contact = @{ tableName = '$(CMR_TEST_TABLE)' } } } }
            }
        }
        $manifest['configurationFiles'] = @(@{ path = 'public/settings.json'; buildPath = 'settings.json' })
        $manifest | ConvertTo-Json -Depth 50 | Set-Content -LiteralPath $manifestPath

        $targetAppId = [guid]::NewGuid().ToString()
        $projectId = [guid]::NewGuid().ToString()
        $repositoryId = [guid]::NewGuid().ToString()
        $environmentId = [guid]::NewGuid().ToString()
        $cloneUrl = 'https://target.environment.api.powerplatform.com/appframework/projects/11111111-2222-3333-4444-555555555555/git/repositories/66666666-7777-8888-9999-000000000000'
        $commitSha = '0123456789abcdef0123456789abcdef01234567'
        $script:sourceOverrideSettings = $null
        $script:sourceOverrideConfig = $null
        Mock Invoke-CmrApi {
            if ($Method -eq 'GET' -and $Path -match '^/appframework/apps\?api-version=1&permission=') { return @{ value = @() } }
            if ($Method -eq 'POST' -and $Path -eq '/managedprojects/projects?api-version=1') { return @{ projectId = $projectId; repositoryId = $repositoryId; cloneUrl = $cloneUrl; repoType = 'Native'; environmentId = $environmentId } }
            if ($Method -eq 'POST' -and $Path -eq '/appframework/apps?api-version=1') { return @{ id = $targetAppId; displayName = 'Contacts (ALM4Dataverse)'; environmentId = $environmentId; repoType = 'Native'; cloneUrl = $cloneUrl; projectId = $projectId; repositoryId = $repositoryId } }
            if ($Method -eq 'POST' -and $Path -eq "/appframework/apps/$targetAppId/build?api-version=1") { return $null }
            if ($Method -eq 'GET' -and $Path -eq "/appframework/apps/$targetAppId/commitBuildOperations/${commitSha}?api-version=1") { return @{ status = 'Succeeded' } }
            if ($Method -eq 'POST' -and $Path -eq "/appframework/apps/$targetAppId/deploy?api-version=1") { return $null }
            throw "Unexpected CMR API call $Method $Path"
        }
        Mock Invoke-CmrGitCommand {
            if ($Arguments[0] -eq 'clone') {
                $clonePath = [string]$Arguments[3]
                New-Item -ItemType Directory -Path (Join-Path $clonePath '.git') -Force | Out-Null
                return @()
            }
            if ($Arguments[0] -eq 'add') {
                $script:sourceOverrideSettings = Get-Content -LiteralPath (Join-Path $WorkingDirectory 'public/settings.json') -Raw
                $script:sourceOverrideConfig = Get-Content -LiteralPath (Join-Path $WorkingDirectory 'ms.config.json') -Raw | ConvertFrom-Json
                return @()
            }
            if ($Arguments[0] -eq 'status') { return ' M src/main.ts' }
            if ($Arguments[0] -eq 'branch') { return 'main' }
            if ($Arguments[0] -eq 'rev-parse') { return $commitSha }
            return @()
        }
        Mock Get-PowerPlatformApiAccessToken { 'pipeline-access-token' }

        $savedApiUrl = $env:CMR_API_URL
        $savedTable = $env:CMR_TEST_TABLE
        $savedShow = $env:CMR_SHOW_HEADER
        try {
            $env:CMR_API_URL = 'https://source.example/api'
            $env:CMR_TEST_TABLE = 'contacts_source'
            $env:CMR_SHOW_HEADER = 'false'
            $entry = @{
                key            = $sourceAppId
                displayName    = 'Contacts (ALM4Dataverse)'
                deploymentMode = 'source'
                connectionReferenceOverrides = @{
                    '11111111-2222-3333-4444-555555555555' = @{
                        dataSets = @{ current = @{ dataSources = @{ contact = @{ tableName = '$(CMR_TEST_TABLE)' } } } }
                    }
                }
                appSettings       = @{ showHeader = '$(CMR_SHOW_HEADER)' }
                configurationFiles = @(@{ path = 'public/settings.json'; buildPath = 'settings.json' })
            }
            Deploy-CmrApp -Config @{ cmrApps = @($entry); cmrCliVersion = '1.2.0'; cmrNodeVersion = '24.11.1' } -ArtifactsPath $artifactRoot -EnvironmentContext @{ EnvironmentId = $environmentId }
        }
        finally {
            $env:CMR_API_URL = $savedApiUrl
            $env:CMR_TEST_TABLE = $savedTable
            $env:CMR_SHOW_HEADER = $savedShow
        }

        $script:sourceOverrideSettings | ConvertFrom-Json | ForEach-Object { $_.api | Should -Be 'https://source.example/api'; $_.table | Should -Be 'contacts_source' }
        $script:sourceOverrideConfig.appSettings.showHeader | Should -BeFalse
        $script:sourceOverrideConfig.connectionReferences.'11111111-2222-3333-4444-555555555555'.dataSets.current.dataSources.contact.tableName | Should -Be 'contacts_source'
    }
}

Describe 'CMR CLI authentication' {
    BeforeEach {
        $script:cmrAuthEnvironmentNames = @(
            'AZURE_CLIENT_ID',
            'AZURE_TENANT_ID',
            'AZURE_CLIENT_SECRET',
            'MS_CLI_USE_SP_AUTH',
            'MS_CLI_SP_CLIENT_ID',
            'MS_CLI_SP_CLIENT_SECRET',
            'MS_CLI_SP_TENANT_ID',
            'CI',
            'MS_CLI_USE_HTTP_FORWARD',
            'MS_CLI_HTTP_FORWARD_URL',
            'MS_CLI_HTTP_FORWARD_AUTH_TOKEN',
            'MS_CLI_HTTP_FORWARD_TENANT_ID'
        )
        $script:cmrSavedAuthEnvironment = @{}
        foreach ($name in $script:cmrAuthEnvironmentNames) {
            $script:cmrSavedAuthEnvironment[$name] = [Environment]::GetEnvironmentVariable($name, 'Process')
        }

        $env:AZURE_CLIENT_ID = 'test-client-id'
        $env:AZURE_TENANT_ID = 'test-tenant-id'
        $env:AZURE_CLIENT_SECRET = 'test-client-secret'
        $env:MS_CLI_USE_SP_AUTH = 'old-sp'
        $env:MS_CLI_SP_CLIENT_ID = 'old-client'
        $env:MS_CLI_SP_CLIENT_SECRET = 'old-secret'
        $env:MS_CLI_SP_TENANT_ID = 'old-tenant'
        $env:CI = 'true'
        $env:MS_CLI_USE_HTTP_FORWARD = 'old-forward'
        $env:MS_CLI_HTTP_FORWARD_URL = 'http://old-forward'
        $env:MS_CLI_HTTP_FORWARD_AUTH_TOKEN = 'old-token'
        $env:MS_CLI_HTTP_FORWARD_TENANT_ID = 'old-forward-tenant'
        $script:cmrObservedAuth = $null
        Mock Get-CmrNodeRuntime {
            [pscustomobject]@{ NodeDirectory = '/node'; NodePath = '/node/node' }
        }
        Mock Get-PowerPlatformApiAccessToken { 'pipeline-access-token' }
        Mock Get-Command { [pscustomobject]@{ Source = 'Invoke-CmrTestNpm' } } -ParameterFilter { $Name -eq 'npm' }
    }

    AfterEach {
        foreach ($name in $script:cmrAuthEnvironmentNames) {
            [Environment]::SetEnvironmentVariable($name, $script:cmrSavedAuthEnvironment[$name], 'Process')
        }
    }

    It 'uses service-principal auth and restores prior CLI environment values' {
        $workingDirectory = Join-Path $TestDrive 'work'
        New-Item -ItemType Directory -Path $workingDirectory -Force | Out-Null
        Invoke-CmrCli -Arguments @('app', 'info') -WorkingDirectory $workingDirectory -CliVersion '1.0.1' -NodeVersion '24.11.1' | Should -Match '"ok":true'

        $script:cmrObservedAuth.UseServicePrincipal | Should -Be 'true'
        $script:cmrObservedAuth.ClientId | Should -Be 'test-client-id'
        $script:cmrObservedAuth.ClientSecret | Should -Be 'test-client-secret'
        $script:cmrObservedAuth.TenantId | Should -Be 'test-tenant-id'
        $script:cmrObservedAuth.CI | Should -Be 'true'
        $script:cmrObservedAuth.UseHttpForward | Should -BeNullOrEmpty
        $script:cmrObservedAuth.ForwardUrl | Should -BeNullOrEmpty
        $script:cmrObservedAuth.ForwardToken | Should -BeNullOrEmpty
        $script:cmrObservedAuth.ForwardTenantId | Should -BeNullOrEmpty
        $env:MS_CLI_USE_SP_AUTH | Should -Be 'old-sp'
        $env:MS_CLI_SP_CLIENT_SECRET | Should -Be 'old-secret'
        $env:MS_CLI_USE_HTTP_FORWARD | Should -Be 'old-forward'
        $env:MS_CLI_HTTP_FORWARD_URL | Should -Be 'http://old-forward'
        Should -Invoke Get-PowerPlatformApiAccessToken -Times 0 -Exactly
    }

    It 'rejects workload identity for CLI-authenticated CMR commands' {
        $env:AZURE_CLIENT_SECRET = $null
        $workingDirectory = Join-Path $TestDrive 'work'
        New-Item -ItemType Directory -Path $workingDirectory -Force | Out-Null
        {
            Invoke-CmrCli -Arguments @('app', 'info') -WorkingDirectory $workingDirectory -CliVersion '1.2.0' -NodeVersion '24.11.1'
        } | Should -Throw '*CMR CLI commands that authenticate require AZURE_CLIENT_SECRET*Power Platform API directly*'

        $env:MS_CLI_USE_HTTP_FORWARD | Should -Be 'old-forward'
        $env:MS_CLI_HTTP_FORWARD_AUTH_TOKEN | Should -Be 'old-token'
        Should -Invoke Get-PowerPlatformApiAccessToken -Times 0 -Exactly
        Should -Invoke Get-Command -Times 0 -Exactly -ParameterFilter { $Name -eq 'npm' }
    }

    It 'runs local app packing without credentials when CI would otherwise force service-principal auth' {
        $env:AZURE_CLIENT_ID = $null
        $env:AZURE_TENANT_ID = $null
        $env:AZURE_CLIENT_SECRET = $null
        $workingDirectory = Join-Path $TestDrive 'work'
        New-Item -ItemType Directory -Path $workingDirectory -Force | Out-Null

        Invoke-CmrCli -Arguments @('app', 'pack', '--non-interactive', '--json') -WorkingDirectory $workingDirectory -CliVersion '1.0.1' -NodeVersion '24.11.1' | Should -Match '"ok":true'

        $script:cmrObservedAuth.CI | Should -BeNullOrEmpty
        $script:cmrObservedAuth.UseServicePrincipal | Should -BeNullOrEmpty
        $script:cmrObservedAuth.ClientId | Should -BeNullOrEmpty
        $script:cmrObservedAuth.ClientSecret | Should -BeNullOrEmpty
        $script:cmrObservedAuth.TenantId | Should -BeNullOrEmpty
        $env:CI | Should -Be 'true'
        $env:MS_CLI_USE_SP_AUTH | Should -Be 'old-sp'
        $env:MS_CLI_SP_CLIENT_SECRET | Should -Be 'old-secret'
        Should -Invoke Get-PowerPlatformApiAccessToken -Times 0 -Exactly
    }

    It 'acquires a token for managed Git when service-principal auth is selected' {
        $workingDirectory = Join-Path $TestDrive 'work'
        New-Item -ItemType Directory -Path $workingDirectory -Force | Out-Null
        $cloneUrl = 'https://test.environment.api.powerplatform.com/appframework/git/repositories/test'

        Invoke-CmrCli -Arguments @('app', 'clone') -WorkingDirectory $workingDirectory -CliVersion '1.0.1' -NodeVersion '24.11.1' -GitAuthorizationUrl $cloneUrl | Should -Match '"ok":true'

        Should -Invoke Get-PowerPlatformApiAccessToken -Times 1 -Exactly
    }
}

Describe 'CMR cloud selection' {
    It 'uses the configured cloud when the source app does not record one' {
        $sourceRoot = Join-Path $TestDrive 'cloud-source'
        New-Item -ItemType Directory -Path $sourceRoot -Force | Out-Null
        $appId = [guid]::NewGuid().ToString()
        $appPath = Join-Path $sourceRoot (Join-Path 'cmr-apps' $appId)
        Write-CmrTestProject -Path $appPath -AppId $appId -EnvironmentId ([guid]::NewGuid().ToString())
        $entry = @(Get-CmrAppEntry -Config @{ cmrApps = @($appId); cloud = 'test' } -BaseDirectory $sourceRoot)[0]

        $definition = Get-CmrAppDefinition -Entry $entry -Cloud 'test'

        $definition.Cloud | Should -Be 'test'
    }

    It 'accepts a source app cloud when no cloud is configured' {
        $sourceRoot = Join-Path $TestDrive 'cloud-source-app'
        New-Item -ItemType Directory -Path $sourceRoot -Force | Out-Null
        $appId = [guid]::NewGuid().ToString()
        $appPath = Join-Path $sourceRoot (Join-Path 'cmr-apps' $appId)
        Write-CmrTestProject -Path $appPath -AppId $appId -EnvironmentId ([guid]::NewGuid().ToString()) -Cloud 'preprod'
        $entry = @(Get-CmrAppEntry -Config @{ cmrApps = @($appId) } -BaseDirectory $sourceRoot)[0]

        (Get-CmrAppDefinition -Entry $entry).Cloud | Should -Be 'preprod'
    }

    It 'rejects a configured cloud that does not match the source app' {
        $sourceRoot = Join-Path $TestDrive 'cloud-mismatch'
        New-Item -ItemType Directory -Path $sourceRoot -Force | Out-Null
        $appId = [guid]::NewGuid().ToString()
        $appPath = Join-Path $sourceRoot (Join-Path 'cmr-apps' $appId)
        Write-CmrTestProject -Path $appPath -AppId $appId -EnvironmentId ([guid]::NewGuid().ToString()) -Cloud 'test'
        $entry = @(Get-CmrAppEntry -Config @{ cmrApps = @($appId) } -BaseDirectory $sourceRoot)[0]

        { Get-CmrAppDefinition -Entry $entry -Cloud 'public' } |
            Should -Throw '*does not match the source app''s ms.config.json cloud*'
    }

    It 'rejects unsupported cloud names' {
        { Assert-CmrCloud -Cloud 'moon' } | Should -Throw '*cloud ''moon'' is invalid*'
        { Get-CmrAppEntry -Config @{ cmrApps = @([guid]::NewGuid().ToString()); cloud = 'moon' } -BaseDirectory $TestDrive -AllowMissingProject } |
            Should -Throw '*cloud ''moon'' is invalid*'
    }

    It 'accepts managed Git URLs only from the configured cloud' {
        $savedCloud = $script:AlmCloudConfiguration
        $script:AlmCloudConfiguration = Get-AlmCloudConfiguration -Cloud 'usgov'
        try {
            { Assert-CmrManagedGitUrl -Url 'https://example.environment.api.gov.powerplatform.microsoft.us/git/clone' } |
                Should -Not -Throw
            { Assert-CmrManagedGitUrl -Url 'https://example.environment.api.powerplatform.com/git/clone' } |
                Should -Throw '*unsupported platform-managed Git URL*'
        }
        finally {
            $script:AlmCloudConfiguration = $savedCloud
        }
    }
}

Describe 'CMR environment API' {
    It 'builds environment API hosts for the configured cloud' {
        $savedCloud = $script:AlmCloudConfiguration
        try {
            $script:AlmCloudConfiguration = $null
            Get-CmrEnvironmentApiBaseUrl -EnvironmentId '12345678-1234-1234-1234-1234567890ab' |
                Should -Be 'https://123456781234123412341234567890.ab.environment.api.powerplatform.com'
            Get-CmrEnvironmentApiBaseUrl -EnvironmentId 'Default-12345678-1234-1234-1234-1234567890ab' |
                Should -Be 'https://123456781234123412341234567890.ab.environment.api.powerplatform.com'
            { Get-CmrEnvironmentApiBaseUrl -EnvironmentId 'not-a-guid' } | Should -Throw '*environment ID*invalid*'

            $script:AlmCloudConfiguration = Get-AlmCloudConfiguration -Cloud 'usgov'
            Get-CmrEnvironmentApiBaseUrl -EnvironmentId '12345678-1234-1234-1234-1234567890ab' |
                Should -Be 'https://123456781234123412341234567890.ab.environment.api.gov.powerplatform.microsoft.us'
        }
        finally {
            $script:AlmCloudConfiguration = $savedCloud
        }
    }

    It 'calls the environment API with the workload identity token and JSON body' {
        $script:cmrApiRequest = $null
        Mock Get-PowerPlatformApiAccessToken { 'pipeline-token' }
        Mock Invoke-WebRequest {
            $script:cmrApiRequest = [pscustomobject]@{
                Method = $Method
                Uri = $Uri
                Authorization = $Headers.Authorization
                ContentType = $ContentType
                Body = $Body
                InFile = $InFile
            }
            [pscustomobject]@{ Content = '{"id":"11111111-2222-3333-4444-555555555555"}' }
        }

        $result = Invoke-CmrApi `
            -EnvironmentId '12345678-1234-1234-1234-1234567890ab' `
            -Method POST `
            -Path '/appframework/apps?api-version=1' `
            -Body ([ordered]@{ displayName = 'Contacts' }) `
            -Operation 'app create'

        $result['id'] | Should -Be '11111111-2222-3333-4444-555555555555'
        $script:cmrApiRequest.Method | Should -Be 'POST'
        $script:cmrApiRequest.Uri | Should -Be 'https://123456781234123412341234567890.ab.environment.api.powerplatform.com/appframework/apps?api-version=1'
        $script:cmrApiRequest.Authorization | Should -Be 'Bearer pipeline-token'
        $script:cmrApiRequest.ContentType | Should -Be 'application/json'
        $script:cmrApiRequest.Body | Should -Match '"displayName":"Contacts"'
        $script:cmrApiRequest.InFile | Should -BeNullOrEmpty

        Mock Invoke-WebRequest { [pscustomobject]@{ Content = 'not-json' } }
        {
            Invoke-CmrApi -EnvironmentId '12345678-1234-1234-1234-1234567890ab' -Method GET -Path '/appframework/apps' -Operation 'app list'
        } | Should -Throw '*returned invalid JSON*'

        {
            Invoke-CmrApi -EnvironmentId '12345678-1234-1234-1234-1234567890ab' -Method GET -Path 'https://other.example/appframework/apps' -Operation 'app list'
        } | Should -Throw '*outside the selected Power Platform API host*'
    }

    It 'retries transient CMR GET failures but not mutations' {
        Mock Get-PowerPlatformApiAccessToken { 'pipeline-token' }
        Mock Start-Sleep {}
        $script:cmrGetAttempts = 0
        Mock Invoke-WebRequest {
            $script:cmrGetAttempts++
            if ($script:cmrGetAttempts -lt 3) { throw 'transient environment API failure' }
            [pscustomobject]@{ Content = '{"value":true}' }
        }

        $result = Invoke-CmrApi `
            -EnvironmentId '12345678-1234-1234-1234-1234567890ab' `
            -Method GET `
            -Path '/copilotgovernance/settings' `
            -Operation 'governance setting'

        $result['value'] | Should -BeTrue
        $script:cmrGetAttempts | Should -Be 3
        Should -Invoke Invoke-WebRequest -Times 3 -Exactly -ParameterFilter {
            $Method -eq 'GET' -and $TimeoutSec -eq 120
        }
        Should -Invoke Start-Sleep -Times 2 -Exactly -ParameterFilter { $Milliseconds -eq 500 }

        $script:cmrPostAttempts = 0
        Mock Invoke-WebRequest { $script:cmrPostAttempts++; throw 'transient mutation failure' }
        {
            Invoke-CmrApi `
                -EnvironmentId '12345678-1234-1234-1234-1234567890ab' `
                -Method POST `
                -Path '/appframework/apps?api-version=1' `
                -Body @{ displayName = 'Contacts' } `
                -Operation 'app create'
        } | Should -Throw "*CMR API operation 'app create' failed*"
        $script:cmrPostAttempts | Should -Be 1
        Should -Invoke Invoke-WebRequest -Times 1 -Exactly -ParameterFilter {
            $Method -eq 'POST' -and $TimeoutSec -eq 120
        }
    }

    It 'uses the tenant Power Platform API host for tenant-scoped preview routes' {
        $script:cmrApiRequest = $null
        Mock Get-PowerPlatformApiAccessToken { 'pipeline-token' }
        Mock Invoke-WebRequest {
            $script:cmrApiRequest = [pscustomobject]@{ Method = $Method; Uri = $Uri; Authorization = $Headers.Authorization }
            [pscustomobject]@{ Content = '{"settingName":"ManagedApps_AppCreationFromCLI","value":true}' }
        }

        $result = Invoke-CmrApi `
            -EnvironmentId '12345678-1234-1234-1234-1234567890ab' `
            -Method GET `
            -Path '/copilotgovernance/environments/12345678-1234-1234-1234-1234567890ab/settings/ManagedApps_AppCreationFromCLI?api-version=2024-10-01' `
            -Operation 'governance setting' `
            -PowerPlatformApiHost

        $result['value'] | Should -BeTrue
        $script:cmrApiRequest.Method | Should -Be 'GET'
        $script:cmrApiRequest.Uri | Should -Be 'https://api.powerplatform.com/copilotgovernance/environments/12345678-1234-1234-1234-1234567890ab/settings/ManagedApps_AppCreationFromCLI?api-version=2024-10-01'
        $script:cmrApiRequest.Authorization | Should -Be 'Bearer pipeline-token'

        {
            Invoke-CmrApi -EnvironmentId '12345678-1234-1234-1234-1234567890ab' -Method GET -Path 'https://other.example/copilotgovernance/settings' -Operation 'governance setting' -PowerPlatformApiHost
        } | Should -Throw '*outside the selected Power Platform API host*'
    }

    It 'follows app list pagination and rejects invalid app IDs' {
        $script:cmrListPaths = [System.Collections.Generic.List[string]]::new()
        Mock Invoke-CmrApi {
            $script:cmrListPaths.Add($Path)
            if ($Path -match '^/appframework/apps\?api-version=1&permission=') {
                return @{
                    value = @(@{ id = '11111111-2222-3333-4444-555555555555'; displayName = 'First' })
                    nextLink = 'https://123456781234123412341234567890.ab.environment.api.powerplatform.com/appframework/apps?api-version=1&permission=Repositories.Repositories.Write&%24skiptoken=next'
                }
            }
            return @{
                value = @(
                    @{ id = '11111111-2222-3333-4444-555555555555'; displayName = 'First' }
                    @{ id = '66666666-7777-8888-9999-000000000000'; displayName = 'Second' }
                )
            }
        }

        $apps = @(Get-CmrApiAppList -EnvironmentId '12345678-1234-1234-1234-1234567890ab')
        $apps.Count | Should -Be 2
        $apps[1]['displayName'] | Should -Be 'Second'
        $script:cmrListPaths.Count | Should -Be 2
        $script:cmrListPaths[0] | Should -Be '/appframework/apps?api-version=1&permission=Repositories.Repositories.Write'

        $script:cmrListPaths.Clear()
        Mock Invoke-CmrApi {
            $script:cmrListPaths.Add($Path)
            return @{ value = @(@{ id = '11111111-2222-3333-4444-555555555555'; displayName = 'Artifact Target' }) }
        }
        $playApps = @(Get-CmrApiAppList -EnvironmentId '12345678-1234-1234-1234-1234567890ab' -Permission 'Repositories.MicrosoftApps.Play.Read')
        $playApps.Count | Should -Be 1
        $script:cmrListPaths[0] | Should -Be '/appframework/apps?api-version=1&permission=Repositories.MicrosoftApps.Play.Read'

        { Get-CmrApiAppInfo -EnvironmentId '12345678-1234-1234-1234-1234567890ab' -AppId 'not-a-guid' } |
            Should -Throw '*app identifier*invalid*'
    }

    It 'uses read access when resolving artifact target apps and repository access for source targets' {
        $environmentId = '12345678-1234-1234-1234-1234567890ab'
        $script:cmrTargetListPaths = [System.Collections.Generic.List[string]]::new()
        Mock Invoke-CmrApi {
            $script:cmrTargetListPaths.Add($Path)
            if ($Method -eq 'GET' -and $Path -match '^/appframework/apps\?api-version=1&permission=') {
                return @{ value = @() }
            }
            throw "Unexpected CMR API call $Method $Path"
        }

        Get-CmrTargetApp -TargetDisplayName 'Externally Built' -DeploymentMode 'artifact' -EnvironmentId $environmentId | Should -BeNullOrEmpty
        Get-CmrTargetApp -TargetDisplayName 'Native Target' -DeploymentMode 'source' -EnvironmentId $environmentId | Should -BeNullOrEmpty
        $script:cmrTargetListPaths.Count | Should -Be 2
        $script:cmrTargetListPaths[0] | Should -Be '/appframework/apps?api-version=1&permission=Repositories.MicrosoftApps.Play.Read'
        $script:cmrTargetListPaths[1] | Should -Be '/appframework/apps?api-version=1&permission=Repositories.Repositories.Write'
    }

    It 'creates native projects and apps through the new API' {
        $script:cmrApiBodies = [System.Collections.Generic.List[object]]::new()
        Mock Invoke-CmrApi {
            $script:cmrApiBodies.Add([pscustomobject]@{ Method = $Method; Path = $Path; Body = $Body })
            if ($Path -eq '/managedprojects/projects?api-version=1') {
                return @{
                    projectId = '11111111-2222-3333-4444-555555555555'
                    repositoryId = '66666666-7777-8888-9999-000000000000'
                }
            }
            return @{
                id = 'aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee'
                repoType = 'Native'
                environmentId = '12345678-1234-1234-1234-1234567890ab'
            }
        }

        $created = New-CmrNativeApp -EnvironmentId '12345678-1234-1234-1234-1234567890ab' -DisplayName 'Contacts (ALM4Dataverse)'
        $created['id'] | Should -Be 'aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee'
        $script:cmrApiBodies.Count | Should -Be 2
        $script:cmrApiBodies[1].Body['projectId'] | Should -Be '11111111-2222-3333-4444-555555555555'
        $script:cmrApiBodies[1].Body['repositoryId'] | Should -Be '66666666-7777-8888-9999-000000000000'
        $script:cmrApiBodies[1].Body['origin'] | Should -Be 'managedapps-cli'

        $script:cmrApiBodies.Clear()
        Mock Invoke-CmrApi {
            $script:cmrApiBodies.Add([pscustomobject]@{ Body = $Body })
            return @{
                id = 'aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee'
                repoType = 'ExternallyProvidedBuild'
            }
        }
        $external = New-CmrExternalArtifactApp -EnvironmentId '12345678-1234-1234-1234-1234567890ab' -DisplayName 'Contacts (ALM4Dataverse)'
        $external['repoType'] | Should -Be 'ExternallyProvidedBuild'
        $script:cmrApiBodies[0].Body['repositoryId'] | Should -Be '00000000-0000-0000-0000-000000000000'

        Mock Invoke-CmrApi { return @{ projectId = 'not-a-guid'; repositoryId = 'also-not-a-guid' } }
        {
            New-CmrNativeApp -EnvironmentId '12345678-1234-1234-1234-1234567890ab' -DisplayName 'Broken'
        } | Should -Throw '*invalid repository details*'
    }

    It 'builds and reports failed build operations' {
        $script:cmrBuildStatus = 'Succeeded'
        Mock Invoke-CmrApi {
            if ($Method -eq 'GET') {
                return @{
                    status = $script:cmrBuildStatus
                    result = @{ error = @{ message = 'Build failed at https://example.test/log' } }
                }
            }
            return $null
        }

        { Invoke-CmrApiBuild -EnvironmentId '12345678-1234-1234-1234-1234567890ab' -AppId '11111111-2222-3333-4444-555555555555' -CommitSha '0123456789abcdef0123456789abcdef01234567' } |
            Should -Not -Throw

        $script:cmrBuildStatus = 'Failed'
        {
            Invoke-CmrApiBuild -EnvironmentId '12345678-1234-1234-1234-1234567890ab' -AppId '11111111-2222-3333-4444-555555555555' -CommitSha '0123456789abcdef0123456789abcdef01234567'
        } | Should -Throw '*Failed*Build failed at <URL>*'
    }
}

Describe 'CMR CLI version selection' {
    It 'resolves floating npm selectors to exact versions and leaves exact selectors unchanged' {
        $script:CmrResolvedCliVersions = @{}
        Mock Get-CmrNodeRuntime { [pscustomobject]@{ NpmPath = 'npm' } }
        Mock Invoke-CheckedNativeCommand {
            if ($Arguments -contains 'version') {
                return '1.0.1'
            }
            return '["1.0.1","1.1.0-beta.1","1.1.0-beta.2"]'
        }

        Resolve-CmrCliVersion -VersionSpecifier '' -NodeVersion '24.11.1' | Should -Be '1.0.1'
        Resolve-CmrCliVersion -VersionSpecifier 'prerelease' -NodeVersion '24.11.1' | Should -Be '1.1.0-beta.2'
        Resolve-CmrCliVersion -VersionSpecifier '1.2.3' -NodeVersion '24.11.1' | Should -Be '1.2.3'
        Should -Invoke Invoke-CheckedNativeCommand -Times 2 -Exactly
    }

    It 'rejects unsupported floating selectors' {
        { Assert-CmrCliVersionSpecifier -VersionSpecifier 'canary' } | Should -Throw '*is invalid*'
    }
}
