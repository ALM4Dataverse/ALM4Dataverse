BeforeAll {
    $repoRoot = Split-Path $PSScriptRoot -Parent
    . (Join-Path $repoRoot 'pipelines/scripts/common.ps1')
    . (Join-Path $repoRoot 'pipelines/scripts/cmr-apps.ps1')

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
            [object[]]$DataSources = @(
                @{
                    connectionReferenceName = '11111111-2222-3333-4444-555555555555'
                    connectorId = 'shared_commondataserviceforapps'
                    displayName = 'Microsoft Dataverse'
                    dataSources = @('commondataserviceforapps', 'contact')
                    tables = @('contact')
                    tableBindings = @(
                        @{
                            logicalName = 'contact'
                            tableName = 'contacts'
                            binding = 'current'
                        }
                    )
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
            schemaVersion = 2
            schema = ''
            targetDisplayName = $TargetDisplayName
            deploymentMode = $DeploymentMode
            buildPath = $BuildPath
            buildCommand = 'npm run build'
            buildEntryPoint = $BuildEntryPoint
            cloud = $Cloud
            version = '0.0'
            dataSources = $DataSources
        }
        $manifest | ConvertTo-Json -Depth 20 | Set-Content -LiteralPath (Join-Path $appPath 'cmr-app.json')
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
    It 'rejects malformed or duplicate app IDs and invalid deployment modes' {
        $sourceRoot = Join-Path $TestDrive 'source'
        New-Item -ItemType Directory -Path $sourceRoot -Force | Out-Null

        @(Get-CmrAppEntry -Config @{ cmrApps = @() } -BaseDirectory $sourceRoot -AllowMissingProject) | Should -HaveCount 0

        {
            Get-CmrAppEntry -Config @{ cmrApps = @('not-a-guid') } -BaseDirectory $sourceRoot -AllowMissingProject
        } | Should -Throw '*must contain a non-zero appId GUID*'

        {
            Get-CmrAppEntry -Config @{ cmrApps = @(@{ appId = [guid]::NewGuid().ToString(); deploymentMode = 'unknown' }) } -BaseDirectory $sourceRoot -AllowMissingProject
        } | Should -Throw '*deploymentMode*invalid*'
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
        $manifest.schemaVersion | Should -Be 2
        $manifest.dataSources[0].connectionReferenceName | Should -Be '11111111-2222-3333-4444-555555555555'
        $manifest.dataSources[0].connectorId | Should -Be 'shared_commondataserviceforapps'
        $manifest.dataSources[0].tables | Should -Contain 'contact'
        $manifest.dataSources[0].dataSources | Should -Contain 'commondataserviceforapps'
        $manifest.dataSources[0].tableBindings[0].logicalName | Should -Be 'contact'
        $manifest.dataSources[0].tableBindings[0].tableName | Should -Be 'contacts'
        $manifest.dataSources[0].tableBindings[0].binding | Should -Be 'current'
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
        @($manifest['dataSources']).Count | Should -Be 0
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
            cmrApps = @(@{ appId = $appId; deploymentMode = 'source' })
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
                cmrApps = @(@{ appId = $appId; deploymentMode = 'source' })
                cmrCliVersion = '1.0.1'
                cmrNodeVersion = '24.11.1'
            } -SourceDirectory $sourceRoot -ArtifactStagingDirectory $artifactRoot
        } | Should -Throw '*unsafe file*client-private.key*'
    }
}

Describe 'CMR Dataverse table data-source metadata' {
    It 'reads current and organization bindings and defaults omitted data source names' {
        $plans = @(Get-CmrDataSourcePlan -AppConfig @{
                connectionReferences = @{
                    '11111111-2222-3333-4444-555555555555' = @{
                        id = '/providers/Microsoft.PowerApps/apis/shared_commondataserviceforapps'
                        displayName = 'Microsoft Dataverse'
                        dataSources = @('commondataserviceforapps', 'contact', 'extra_source')
                        dataSets = @{
                            current = @{
                                dataSources = @{
                                    contact = @{ tableName = 'contacts' }
                                }
                            }
                            'https://source.crm.dynamics.com/' = @{
                                dataSources = @{
                                    account = @{ tableName = 'accounts' }
                                }
                            }
                        }
                    }
                }
            })

        $plans.Count | Should -Be 1
        $plans[0].ConnectionReferenceName | Should -Be '11111111-2222-3333-4444-555555555555'
        $plans[0].ConnectorId | Should -Be 'shared_commondataserviceforapps'
        $plans[0].DisplayName | Should -Be 'Microsoft Dataverse'
        $plans[0].DataSources | Should -Contain 'commondataserviceforapps'
        $plans[0].DataSources | Should -Contain 'extra_source'
        $plans[0].DataSources | Should -Contain 'contact'
        $plans[0].DataSources | Should -Contain 'account'
        $contactBinding = @($plans[0].TableBindings | Where-Object { $_.LogicalName -eq 'contact' })[0]
        $contactBinding.TableName | Should -Be 'contacts'
        $contactBinding.Binding | Should -Be 'current'
        $accountBinding = @($plans[0].TableBindings | Where-Object { $_.LogicalName -eq 'account' })[0]
        $accountBinding.TableName | Should -Be 'accounts'
        $accountBinding.Binding | Should -Be 'organization'

        $defaultPlans = @(Get-CmrDataSourcePlan -AppConfig @{
                connectionReferences = @{
                    ref = @{
                        id = '/providers/Microsoft.PowerApps/apis/shared_commondataserviceforapps'
                        dataSets = @{
                            current = @{
                                dataSources = @{
                                    contact = @{ tableName = 'contacts' }
                                }
                            }
                        }
                    }
                }
            })
        $defaultPlans[0].DisplayName | Should -Be 'Microsoft Dataverse'
        $defaultPlans[0].DataSources | Should -Contain 'commondataserviceforapps'
        $defaultPlans[0].DataSources | Should -Contain 'contact'

        @(Get-CmrDataSourcePlan -AppConfig @{ connectionReferences = @{} }).Count | Should -Be 0
    }

    It 'rejects unsupported connectors, datasets and table metadata' {
        { Get-CmrDataSourcePlan -AppConfig @{ connectionReferences = 'not-a-hashtable' } } |
            Should -Throw '*connectionReferences must be a hashtable*'
        { Get-CmrDataSourcePlan -AppConfig @{ connectionReferences = @{ ref = 'not-a-reference' } } } |
            Should -Throw '*connection reference is invalid*'
        { Get-CmrDataSourcePlan -AppConfig @{ connectionReferences = @{ ref = @{ id = 'invalid'; dataSets = @{} } } } } |
            Should -Throw '*invalid connector identifier*'
        { Get-CmrDataSourcePlan -AppConfig @{ connectionReferences = @{ ref = @{ id = '/providers/Microsoft.PowerApps/apis/shared_office365'; dataSets = @{} } } } } |
            Should -Throw '*is not supported for automated environment provisioning*'
        { Get-CmrDataSourcePlan -AppConfig @{ connectionReferences = @{ ref = @{ id = '/providers/Microsoft.PowerApps/apis/shared_commondataserviceforapps' } } } } |
            Should -Throw '*has no Dataset metadata*'
        { Get-CmrDataSourcePlan -AppConfig @{ connectionReferences = @{ ref = @{ id = '/providers/Microsoft.PowerApps/apis/shared_commondataserviceforapps'; dataSets = @{ Default = @{ dataSources = @{ contact = @{ tableName = 'contacts' } } } } } } } } |
            Should -Throw '*unsupported Dataverse dataset ''Default''*'
        { Get-CmrDataSourcePlan -AppConfig @{ connectionReferences = @{ ref = @{ id = '/providers/Microsoft.PowerApps/apis/shared_commondataserviceforapps'; dataSets = @{ current = @{ dataSources = 'not-a-hashtable' } } } } } } |
            Should -Throw '*has no data sources*'
        { Get-CmrDataSourcePlan -AppConfig @{ connectionReferences = @{ ref = @{ id = '/providers/Microsoft.PowerApps/apis/shared_commondataserviceforapps'; dataSets = @{ current = @{ dataSources = @{ contact = @{} } } } } } } } |
            Should -Throw '*valid logical name and entity set name*'
        { Get-CmrDataSourcePlan -AppConfig @{ connectionReferences = @{ ref = @{ id = '/providers/Microsoft.PowerApps/apis/shared_commondataserviceforapps'; dataSets = @{ current = @{ dataSources = @{ 'bad-name' = @{ tableName = 'contacts' } } } } } } } } |
            Should -Throw '*valid logical name and entity set name*'
        { Get-CmrDataSourcePlan -AppConfig @{ connectionReferences = @{ ref = @{ id = '/providers/Microsoft.PowerApps/apis/shared_commondataserviceforapps'; dataSets = @{ current = @{ dataSources = @{ contact = @{ tableName = 'contacts' } } } }; dataSources = 'contact' } } } } |
            Should -Throw '*invalid dataSources metadata*'
        { Get-CmrDataSourcePlan -AppConfig @{ connectionReferences = @{ ref = @{ id = '/providers/Microsoft.PowerApps/apis/shared_commondataserviceforapps'; dataSets = @{ current = @{ dataSources = @{ contact = @{ tableName = 'contacts' } } } }; dataSources = @('bad-name') } } } } |
            Should -Throw '*invalid data source name*'
        { Get-CmrDataSourcePlan -AppConfig @{ connectionReferences = @{ ref = @{ id = '/providers/Microsoft.PowerApps/apis/shared_commondataserviceforapps'; dataSets = @{ current = @{ dataSources = @{} } } } } } } |
            Should -Throw '*no Dataverse table metadata*'
    }

    It 'rejects conflicting or duplicate Dataverse table bindings' {
        { Get-CmrDataSourcePlan -AppConfig @{
                connectionReferences = @{
                    ref = @{
                        id = '/providers/Microsoft.PowerApps/apis/shared_commondataserviceforapps'
                        dataSets = @{
                            current = @{ dataSources = @{ contact = @{ tableName = 'contacts' } } }
                            'https://source.crm.dynamics.com' = @{ dataSources = @{ contact = @{ tableName = 'contacts' } } }
                        }
                    }
                }
            } } | Should -Throw '*conflicting dataset bindings*'

        { Get-CmrDataSourcePlan -AppConfig @{
                connectionReferences = @{
                    one = @{
                        id = '/providers/Microsoft.PowerApps/apis/shared_commondataserviceforapps'
                        dataSets = @{ current = @{ dataSources = @{ contact = @{ tableName = 'contacts' } } } }
                    }
                    two = @{
                        id = '/providers/Microsoft.PowerApps/apis/shared_commondataserviceforapps'
                        dataSets = @{ current = @{ dataSources = @{ contact = @{ tableName = 'contacts' } } } }
                    }
                }
            } } | Should -Throw '*more than one connection reference*'
    }
}

Describe 'CMR target project configuration' {
    It 'writes organization-bound Dataverse tables against DATAVERSE_URL and rejects invalid URLs' {
        $manifest = @{
            schema = ''
            buildCommand = 'npm run build'
            buildEntryPoint = 'index.html'
            buildPath = 'dist'
            cloud = 'public'
            version = '0.0'
            dataSources = @(
                @{
                    connectionReferenceName = '11111111-2222-3333-4444-555555555555'
                    connectorId = 'shared_commondataserviceforapps'
                    displayName = 'Microsoft Dataverse'
                    dataSources = @('commondataserviceforapps', 'contact')
                    tableBindings = @(
                        @{ logicalName = 'contact'; tableName = 'contacts'; binding = 'organization' }
                    )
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

        $config = Get-CmrTargetProjectConfig @arguments -DataverseUrl 'https://Example.crm.dynamics.com/'
        $reference = $config['connectionReferences']['11111111-2222-3333-4444-555555555555']
        $reference['authenticationType'] | Should -Be 'Oauth'
        $reference.Contains('sharedConnectionId') | Should -BeFalse
        $reference['dataSets'].Contains('https://example.crm.dynamics.com') | Should -BeTrue
        $reference['dataSets']['https://example.crm.dynamics.com']['dataSources']['contact']['tableName'] | Should -Be 'contacts'

        { Get-CmrTargetProjectConfig @arguments -DataverseUrl '' } | Should -Throw '*DATAVERSE_URL is required*'
        { Get-CmrTargetProjectConfig @arguments -DataverseUrl 'http://example.crm.dynamics.com' } | Should -Throw '*HTTPS*'
        { Get-CmrTargetProjectConfig @arguments -DataverseUrl 'https://example.crm.dynamics.com/path' } | Should -Throw '*without a path*'
        { Get-CmrTargetProjectConfig @arguments -DataverseUrl 'https://user:pass@example.crm.dynamics.com' } | Should -Throw '*credentials*'
        { Get-CmrTargetProjectConfig @arguments -DataverseUrl 'https://example.crm.dynamics.com:8443' } | Should -Throw '*HTTPS*'
    }

    It 'rejects unsupported table bindings in build metadata' {
        $manifest = @{
            schema = ''
            buildCommand = 'npm run build'
            buildEntryPoint = 'index.html'
            buildPath = 'dist'
            cloud = 'public'
            version = '0.0'
            dataSources = @(
                @{
                    connectionReferenceName = 'ref'
                    connectorId = 'shared_commondataserviceforapps'
                    displayName = ''
                    tableBindings = @(
                        @{ logicalName = 'contact'; tableName = 'contacts'; binding = 'other' }
                    )
                }
            )
        }
        {
            Get-CmrTargetProjectConfig -Manifest $manifest -TargetDisplayName 'Contacts' -AppId 'aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee' -EnvironmentId '12345678-1234-1234-1234-1234567890ab' -DeploymentMode 'artifact'
        } | Should -Throw '*unsupported Dataverse table binding*'
    }
}

Describe 'CMR app export and deployment' {
    It 'exports platform-managed source without its nested Git metadata' {
        $sourceRoot = Join-Path $TestDrive 'source'
        $appId = [guid]::NewGuid().ToString()
        $environmentId = [guid]::NewGuid().ToString()
        $appPath = Join-Path $sourceRoot (Join-Path 'cmr-apps' $appId)
        Write-CmrTestProject -Path $appPath -AppId $appId -EnvironmentId $environmentId
        $expectedCloneUrl = 'https://example.environment.api.powerplatform.com/appframework/projects/3e9efc1a-2c67-4d5d-98e8-9f3156bc4e51/git/repositories/3e9efc1a-2c67-4d5d-98e8-9f3156bc4e52'
        Mock Invoke-CmrApi {
            if ($Method -eq 'GET' -and $Path -match '^/appframework/apps/[0-9a-f-]+\?api-version=1$') {
                return @{
                    id = [regex]::Match($Path, '^/appframework/apps/([0-9a-f-]+)\?').Groups[1].Value
                    repoType = 'Native'
                    displayName = 'Contacts'
                    cloneUrl = $expectedCloneUrl
                    environmentId = $environmentId
                }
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

        Export-CmrApp -Config @{
            cmrApps = @($appId)
            cmrCliVersion = '1.2.0'
            cmrNodeVersion = '24.11.1'
        } -SourceDirectory $sourceRoot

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
    }

    It 'provisions SSO table data sources and deploys a ZIP containing built assets and target config' {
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
        try {
            $env:DATAVERSE_URL = $null
            $env:AZURE_CLIENT_SECRET = $null
            Deploy-CmrApp -Config @{
                cmrApps = @(@{ appId = $sourceAppId; targetDisplayName = 'Contacts (ALM4Dataverse)' })
                cmrCliVersion = '1.2.0'
                cmrNodeVersion = '24.11.1'
            } -ArtifactsPath $artifactRoot -EnvironmentContext @{ EnvironmentId = $environmentId }
        }
        finally {
            $env:DATAVERSE_URL = $savedDataverseUrl
            $env:AZURE_CLIENT_SECRET = $savedClientSecret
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

    It 'rejects stale or invalid artifact data-source metadata' {
        $artifactRoot = Join-Path $TestDrive 'artifacts-invalid-metadata'
        $sourceAppId = [guid]::NewGuid().ToString()
        $appPath = Write-CmrTestArtifact -ArtifactsPath $artifactRoot -AppId $sourceAppId
        $manifestPath = Join-Path $appPath 'cmr-app.json'
        $original = Get-Content -LiteralPath $manifestPath -Raw

        $manifest = $original | ConvertFrom-Json -AsHashtable
        $manifest['schemaVersion'] = 1
        $manifest | ConvertTo-Json -Depth 20 | Set-Content -LiteralPath $manifestPath
        { Read-CmrArtifactManifest -AppArtifactPath $appPath } | Should -Throw '*unsupported schema*'

        $manifest = $original | ConvertFrom-Json -AsHashtable
        $manifest['dataSources'] = 'contact'
        $manifest | ConvertTo-Json -Depth 20 | Set-Content -LiteralPath $manifestPath
        { Read-CmrArtifactManifest -AppArtifactPath $appPath } | Should -Throw '*invalid dataSources*'

        $manifest = $original | ConvertFrom-Json -AsHashtable
        $manifest['dataSources'][0]['connectorId'] = 'shared_office365'
        $manifest | ConvertTo-Json -Depth 20 | Set-Content -LiteralPath $manifestPath
        { Read-CmrArtifactManifest -AppArtifactPath $appPath } | Should -Throw '*unsupported data source*'

        $manifest = $original | ConvertFrom-Json -AsHashtable
        $manifest['dataSources'][0]['connectionReferenceName'] = ''
        $manifest | ConvertTo-Json -Depth 20 | Set-Content -LiteralPath $manifestPath
        { Read-CmrArtifactManifest -AppArtifactPath $appPath } | Should -Throw '*invalid or duplicate connection reference name*'

        $manifest = $original | ConvertFrom-Json -AsHashtable
        $manifest['dataSources'][0]['dataSources'] = @('bad-name')
        $manifest | ConvertTo-Json -Depth 20 | Set-Content -LiteralPath $manifestPath
        { Read-CmrArtifactManifest -AppArtifactPath $appPath } | Should -Throw '*invalid data source names*'

        $manifest = $original | ConvertFrom-Json -AsHashtable
        $manifest['dataSources'][0].Remove('tableBindings')
        $manifest | ConvertTo-Json -Depth 20 | Set-Content -LiteralPath $manifestPath
        { Read-CmrArtifactManifest -AppArtifactPath $appPath } | Should -Throw '*invalid Dataverse table bindings*'

        $manifest = $original | ConvertFrom-Json -AsHashtable
        $manifest['dataSources'][0]['tableBindings'][0]['binding'] = 'other'
        $manifest | ConvertTo-Json -Depth 20 | Set-Content -LiteralPath $manifestPath
        { Read-CmrArtifactManifest -AppArtifactPath $appPath } | Should -Throw '*invalid Dataverse table binding*'

        $manifest = $original | ConvertFrom-Json -AsHashtable
        $manifest['dataSources'][0]['tableBindings'] = @(
            $manifest['dataSources'][0]['tableBindings'][0],
            $manifest['dataSources'][0]['tableBindings'][0]
        )
        $manifest | ConvertTo-Json -Depth 20 | Set-Content -LiteralPath $manifestPath
        { Read-CmrArtifactManifest -AppArtifactPath $appPath } | Should -Throw '*duplicate Dataverse table ''contact''*'

        $manifest = $original | ConvertFrom-Json -AsHashtable
        $duplicateReference = $manifest['dataSources'][0].Clone()
        $duplicateReference['tableBindings'] = @(
            @{ logicalName = 'account'; tableName = 'accounts'; binding = 'current' }
        )
        $manifest['dataSources'] = @($manifest['dataSources'][0], $duplicateReference)
        $manifest | ConvertTo-Json -Depth 20 | Set-Content -LiteralPath $manifestPath
        { Read-CmrArtifactManifest -AppArtifactPath $appPath } | Should -Throw '*invalid or duplicate connection reference name*'
    }

    It 'rejects an artifact built for a different cloud than the configuration' {
        $artifactRoot = Join-Path $TestDrive 'artifacts-cloud-mismatch'
        $sourceAppId = [guid]::NewGuid().ToString()
        $null = Write-CmrTestArtifact -ArtifactsPath $artifactRoot -AppId $sourceAppId -Cloud 'test'
        Mock Invoke-CmrApi { throw 'The CMR API must not run for a mismatched artifact cloud.' }

        {
            Deploy-CmrApp -Config @{
                cmrApps = @(@{ appId = $sourceAppId; targetDisplayName = 'Contacts (ALM4Dataverse)' })
                cmrCliVersion = '1.2.0'
                cmrNodeVersion = '24.11.1'
                cloud = 'public'
            } -ArtifactsPath $artifactRoot -EnvironmentContext @{ EnvironmentId = [guid]::NewGuid().ToString() }
        } | Should -Throw '*was built for cloud ''test'' but the configuration selects ''public''*'

        Should -Invoke Invoke-CmrApi -Times 0 -Exactly
    }

    It 'deploys source through the target managed Git repository without an artifact' {
        $artifactRoot = Join-Path $TestDrive 'artifacts'
        $sourceAppId = [guid]::NewGuid().ToString()
        $null = Write-CmrTestArtifact -ArtifactsPath $artifactRoot -AppId $sourceAppId -DeploymentMode 'source' -DataSources @()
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
            cmrApps = @(@{ appId = $sourceAppId; deploymentMode = 'source' })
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
        $null = Write-CmrTestArtifact -ArtifactsPath $artifactRoot -AppId $sourceAppId -DataSources @()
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
        } | Should -Throw '*outside the environment API*'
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

        { Get-CmrApiAppInfo -EnvironmentId '12345678-1234-1234-1234-1234567890ab' -AppId 'not-a-guid' } |
            Should -Throw '*app identifier*invalid*'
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
