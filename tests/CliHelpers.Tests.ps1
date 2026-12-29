[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'Body', Justification = 'Pester mock signature mirrors the provider adapter.')]
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'Optional', Justification = 'Pester mock signature mirrors the provider adapter.')]
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'Organization', Justification = 'Pester mock signature mirrors the provider adapter.')]
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'Project', Justification = 'Pester mock signature mirrors the provider adapter.')]
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'Path', Justification = 'Pester mock signature mirrors the provider adapter.')]
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'OrganizationLevel', Justification = 'Pester mock signature mirrors the provider adapter.')]
param()

$script:repoRoot = Split-Path $PSScriptRoot -Parent
$env:ALM4D_CLI_TESTING = '1'
Import-Module (Join-Path $script:repoRoot 'cli/Alm4Dataverse.Cli.psd1') -Force
$script:moduleName = 'Alm4Dataverse.Cli'

AfterAll {
    Remove-Item Env:\ALM4D_CLI_TESTING -ErrorAction SilentlyContinue
}

Describe 'alm4d configuration helpers' {
    InModuleScope 'Alm4Dataverse.Cli' {
        It 'merges defaults, nested maps and appending arrays' {
            $defaults = @{ scalar = 'default'; nested = @{ a = 1; b = 2 }; list = @(1); keep = 'yes' }
            $override = @{ scalar = 'app'; nested = @{ b = 3; c = 4 }; list = @(2); keep = $null; added = $false }
            $merged = Merge-Alm4dConfigValue -Default $defaults -Override $override
            $merged.scalar | Should -Be 'app'
            $merged.nested.a | Should -Be 1
            $merged.nested.b | Should -Be 3
            $merged.list | Should -Be @(1, 2)
            $merged.keep | Should -Be 'yes'
            $merged.added | Should -BeFalse
        }

        It 'updates, inserts and removes root keys while preserving comments' {
            $original = "@{`n    # keep this`n    provider = 'GitHub'`n    old = @(1, 2)`n}`n"
            $updated = ConvertTo-Alm4dConfigText -OriginalText $original -Settings @{ provider = 'azDO'; added = @{ nested = @(3, 4) } } -RemoveKeys @('old')
            $updated | Should -Match '# keep this'
            $updated | Should -Not -Match 'old ='
            $config = ConvertFrom-AlmConfigContentForSetup -ConfigContent $updated
            $config.provider | Should -Be 'azDO'
            $config.added.nested | Should -Be @(3, 4)
        }

        It 'creates a root hashtable when no file exists yet' {
            $text = ConvertTo-Alm4dConfigText -OriginalText '' -Settings @{ provider = 'GitHub' }
            $config = ConvertFrom-AlmConfigContentForSetup -ConfigContent $text
            $config.provider | Should -Be 'GitHub'
        }

        It 'reports structural configuration issues' {
            $valid = @{
                provider = 'GitHub'; repository = 'acme/shared'; ref = 'main'; cloud = 'public'
                branches = @{ main = @{ deploymentEnvironments = @('TEST') } }
                solutions = @(@{ name = 'Core' }); d365Apps = @(@{ uniqueName = 'Sales' })
                modules = @(@{ type = 'bicep'; path = 'infra/main.bicep' }); solutionCheck = @{ failThreshold = 'High' }
                hooks = @{ postExport = @() }
            }
            @(Test-Alm4dConfigData -Config $valid).Count | Should -Be 0

            $invalid = @{
                provider = 'Unknown'; repository = ''; ref = ''; cloud = 'mars'
                branches = @{ main = @{ deploymentEnvironments = @('TEST') }; develop = @{ deploymentEnvironments = @('TEST') } }
                solutions = @(@{ name = 'Dup' }, @{ name = 'Dup' })
                d365Apps = @(@{ uniqueName = 'Sales' }, @{ uniqueName = 'Sales' })
                modules = @(@{ type = 'chef'; path = '' }, @{ type = 'bicep'; path = 'x' }, @{ type = 'bicep'; path = 'x' })
                solutionCheck = @{ failThreshold = 'Extreme' }; hooks = @{ mysteryStage = @() }
            }
            $issues = @(Test-Alm4dConfigData -Config $invalid)
            @($issues | Where-Object { $_.Severity -eq 'error' }).Count | Should -BeGreaterThan 8
            @($issues | Where-Object { $_.Severity -eq 'warning' }).Count | Should -Be 1

            $shapeIssues = @(Test-Alm4dConfigData -Config @{ branches = 'bad'; solutions = 'bad'; d365Apps = @('bad'); modules = @('bad'); hooks = @{ postExport = @() } })
            $shapeIssues.Count | Should -BeGreaterThan 3
        }

        It 'validates requiresDataverse as a Boolean' {
            $invalid = @(Test-Alm4dConfigData -Config @{ requiresDataverse = 'no' })
            @($invalid | Where-Object { $_.Severity -eq 'error' -and $_.Path -eq 'requiresDataverse' }).Count | Should -Be 1
            $valid = @(Test-Alm4dConfigData -Config @{ requiresDataverse = $false })
            @($valid | Where-Object { $_.Severity -eq 'error' -and $_.Path -eq 'requiresDataverse' }).Count | Should -Be 0
        }

        It 'validates deployment ordering, named hooks and data job parallelism' {
            $valid = @{
                hooks = @{
                    afterPublish = @(@{ name = 'pages'; script = 'hooks/pages.ps1'; dependsOn = @('phase:customizationsPublished') })
                    postExport = @('hooks/post.ps1')
                }
                data = @(@{ tableName = 'contoso_item'; name = 'items'; dependsOn = @('phase:postImport') })
                modules = @(@{ type = 'bicep'; path = 'infra/main.bicep'; dependsOn = @('phase:preDeploy') })
                sharepointpnp = @{ sets = @(@{ name = 'core'; path = 'sharepoint/core'; dependsOn = @('data:items', 'phase:afterPublish') }) }
                classicPowerPagesSites = @(@{ name = 'portal'; path = 'sites/portal'; dependsOn = @('sharepoint:core') })
                cmrApps = @(@{ key = 'crm'; dependsOn = @('classicSite:portal') })
                solutions = @(@{ name = 'Core'; codeSites = @(@{ path = 'sites/web'; dependsOn = @('cmrApp:crm') }) })
                dataJobs = @{ maxParallel = 4 }
            }
            @(Test-Alm4dConfigData -Config $valid).Count | Should -Be 0

            $selfDependency = @(Test-Alm4dConfigData -Config @{ data = @(@{ tableName = 'items'; dependsOn = @('items') }) })
            @($selfDependency | Where-Object { $_.Severity -eq 'error' -and $_.Message -like '*must not depend on itself*' }).Count | Should -Be 1
            $unknownReference = @(Test-Alm4dConfigData -Config @{ modules = @(@{ type = 'bicep'; path = 'infra/main.bicep'; dependsOn = @('data:missing') }) })
            @($unknownReference | Where-Object { $_.Message -like '*names unknown deployment step*' }).Count | Should -Be 1
            $cycle = @(Test-Alm4dConfigData -Config @{
                    data = @(
                        @{ tableName = 'first'; dependsOn = @('data:second') }
                        @{ tableName = 'second'; dependsOn = @('data:first') }
                    )
                })
            @($cycle | Where-Object { $_.Message -like '*cycle*' }).Count | Should -Be 1
            $empty = @(Test-Alm4dConfigData -Config @{ classicPowerPagesSites = @(@{ name = 'portal'; path = 'sites/portal'; dependsOn = @('') }) })
            @($empty | Where-Object { $_.Path -like 'classicPowerPagesSites*' -and $_.Severity -eq 'error' }).Count | Should -Be 1
            $hookCycle = @(Test-Alm4dConfigData -Config @{
                    hooks = @{ afterPublish = @(
                            @{ name = 'first'; script = 'first.ps1'; dependsOn = @('hook:second') }
                            @{ name = 'second'; script = 'second.ps1'; dependsOn = @('hook:first') }
                        ) }
                })
            @($hookCycle | Where-Object { $_.Severity -eq 'error' }).Count | Should -BeGreaterThan 0

            $unknownStage = @(Test-Alm4dConfigData -Config @{ hooks = @{ mysteryStage = @('scripts/hook.ps1') } })
            @($unknownStage | Where-Object { $_.Severity -eq 'warning' -and $_.Path -eq 'hooks.mysteryStage' }).Count | Should -Be 1
            $knownNewStages = @(Test-Alm4dConfigData -Config @{ hooks = @{ preImport = @('scripts/pre.ps1'); beforeData = @('scripts/data.ps1'); afterSharePoint = @() } })
            @($knownNewStages | Where-Object { $_.Severity -eq 'warning' }).Count | Should -Be 0

            foreach ($maxParallel in @(0, 9, 'two')) {
                $dataJobs = @(Test-Alm4dConfigData -Config @{ dataJobs = @{ maxParallel = $maxParallel } })
                @($dataJobs | Where-Object { $_.Path -eq 'dataJobs.maxParallel' -and $_.Severity -eq 'error' }).Count | Should -Be 1
            }
            $badDataJobs = @(Test-Alm4dConfigData -Config @{ dataJobs = @('maxParallel') })
            @($badDataJobs | Where-Object { $_.Path -eq 'dataJobs' -and $_.Severity -eq 'error' }).Count | Should -Be 1
        }

        It 'resolves declarative version profiles and capability classifications' {
            Mock Get-AlmSharedTemplateVersion { (Resolve-AlmVersionProfile -Ref "v$(Get-AlmLatestReleaseVersion)").TemplateVersion }
            $catalog = Get-AlmVersionProfileCatalog
            $catalog.Keys | Should -Contain 'v1.26.1'
            $catalog.Keys | Should -Contain 'current'
            (Resolve-AlmVersionProfile -Ref 'v1.26.1').ProfileId | Should -Be 'v1.26.1'
            (Resolve-AlmVersionProfile -Ref 'refs/tags/v1.28.0').Label | Should -Be 'v1.28.0'
            $floating = Resolve-AlmVersionProfile -Ref 'main'
            $floating.Supported | Should -BeTrue
            $floating.Floating | Should -BeTrue
            $floating.ProfileId | Should -Be 'current'
            (Test-AlmFloatingVersionRef -Ref 'v1.28.0') | Should -BeFalse
            (Test-AlmFloatingVersionRef -Ref 'main') | Should -BeTrue
            (Test-AlmFloatingVersionRef -Ref ('a' * 40)) | Should -BeFalse
            (Resolve-AlmVersionProfile -Ref ('a' * 40) -CallerTemplateVersion '6').ProfileId | Should -Be 'v1.28.0'
            (Resolve-AlmVersionProfile -Ref ('a' * 40) -CallerTemplateVersion '6').Floating | Should -BeFalse
            $unknownTagProfile = Resolve-AlmVersionProfile -Ref 'mystery-release' -CallerTemplateVersion '6'
            $unknownTagProfile.Supported | Should -BeFalse
            @($unknownTagProfile.Capabilities).Count | Should -Be 0
            (Resolve-AlmSetupVersionState -Ref 'mystery-release' -CallerTemplateVersion '6').Supported | Should -BeFalse
            $unsupported = Resolve-AlmVersionProfile -Ref 'v0.0.1'
            $unsupported.Supported | Should -BeFalse
            (Test-AlmVersionProfileCapability -ProfileId 'v1.26.1' -Capability 'd365-apps') | Should -BeFalse
            (Test-AlmVersionProfileCapability -ProfileId 'current' -Capability 'd365-apps') | Should -BeTrue
            (Test-AlmVersionProfileCapability -ProfileId 'missing' -Capability 'core') | Should -BeFalse
            (Get-AlmCommandCapability -CommandName 'fabric show') | Should -Be 'fabric'
        (Get-AlmCommandCapability -CommandName 'playwright show') | Should -Be 'playwright'
        (Test-AlmVersionProfileCapability -ProfileId 'current' -Capability 'playwright') | Should -BeTrue
        (Test-AlmVersionProfileCapability -ProfileId 'v1.37.1' -Capability 'playwright') | Should -BeFalse
        (Get-AlmConfigKeyCapability -Key 'playwright') | Should -Be 'playwright'
        (Get-AlmCommandCapability -CommandName 'd365-app add') | Should -Be 'd365-apps'
            (Get-AlmCommandCapability -CommandName 'solution mapping list') | Should -Be 'solution-mappings'
            (Get-AlmCommandCapability -CommandName 'infrastructure-module add') | Should -Be 'infrastructure-modules'
            (Get-AlmCommandCapability -CommandName 'classic-pages list') | Should -Be 'classic-pages'
            (Get-AlmCommandCapability -CommandName 'sharepoint set') | Should -Be 'sharepoint-pnp'
            (Get-AlmCommandCapability -CommandName 'data add') | Should -Be 'configuration-data'
            (Get-AlmCommandCapability -CommandName 'tuning set') | Should -Be 'build-tuning'
            (Get-AlmCommandCapability -CommandName 'runtime set') | Should -Be 'runtime-dependencies'
            (Get-AlmCommandCapability -CommandName 'dataverse-requirement set') | Should -Be 'dataverse-requirement'
            (Get-AlmCommandCapability -CommandName 'dataverse-requirement show') | Should -Be 'dataverse-requirement'
            (Get-AlmConfigKeyCapability -Key 'requiresDataverse') | Should -Be 'dataverse-requirement'
            (Get-AlmConfigKeyCapability -Key 'dataverseDependentModules') | Should -Be 'dataverse-requirement'
            (Get-AlmConfigKeyCapability -Key 'dataverseDependentPowerShellModules') | Should -Be 'dataverse-requirement'
            (Test-AlmVersionProfileCapability -ProfileId 'current' -Capability 'dataverse-requirement') | Should -BeTrue
            (Test-AlmVersionProfileCapability -ProfileId 'v1.37.1' -Capability 'dataverse-requirement') | Should -BeFalse
            (Get-AlmVersionProfileFeatureLabel -Capability 'dataverse-requirement') | Should -Be 'Dataverse requirement'
            (Test-AlmSetupFeatureConfigured -Capability 'dataverse-requirement' -Configuration @{ requiresDataverse = $false }) | Should -BeTrue
            (Test-AlmSetupFeatureConfigured -Capability 'dataverse-requirement' -Configuration @{ requiresDataverse = $true }) | Should -BeFalse
            (Test-AlmSetupFeatureConfigured -Capability 'dataverse-requirement' -Configuration @{ dataverseDependentModules = @('solutions') }) | Should -BeTrue
            (Get-AlmCommandCapability -CommandName 'asset add') | Should -Be 'assets'
            (Get-AlmCommandCapability -CommandName 'hook set') | Should -Be 'hooks'
            (Get-AlmCommandCapability -CommandName 'runner show') | Should -Be 'runner-configuration'
            (Get-AlmCommandCapability -CommandName 'value-source set') | Should -Be 'environment-value-sources'
            (Get-AlmCommandCapability -CommandName 'solution-check set') | Should -Be 'solution-check'
            (Get-AlmCommandCapability -CommandName 'environment add') | Should -Be 'environments-identities'
            (Get-AlmCommandCapability -CommandName 'deployment set') | Should -Be 'deployment'
            (Get-AlmCommandCapability -CommandName 'solution add') | Should -Be 'solutions'
            (Get-AlmCommandCapability -CommandName 'warning list') | Should -Be 'configuration-warnings'
            (Get-AlmCommandCapability -CommandName 'warning add') | Should -Be 'configuration-warnings'
            (Get-AlmCommandCapability -CommandName 'warning error add') | Should -Be 'configuration-warnings'
            (Get-AlmConfigKeyCapability -Key 'warningSuppressions') | Should -Be 'configuration-warnings'
            (Get-AlmConfigKeyCapability -Key 'warningErrors') | Should -Be 'configuration-warnings'
            (Test-AlmVersionProfileCapability -ProfileId 'current' -Capability 'configuration-warnings') | Should -BeTrue
            (Test-AlmVersionProfileCapability -ProfileId 'v1.37.1' -Capability 'configuration-warnings') | Should -BeFalse
            (Get-AlmConfigKeyCapability -Key 'usePackageDeployer') | Should -Be 'package-deployer'
            (Test-AlmVersionProfileCapability -ProfileId 'current' -Capability 'package-deployer') | Should -BeTrue
            (Test-AlmVersionProfileCapability -ProfileId 'v1.37.1' -Capability 'package-deployer') | Should -BeFalse
            (Get-AlmVersionProfileFeatureLabel -Capability 'package-deployer') | Should -Be 'Package Deployer preview'
            (Test-AlmSetupFeatureConfigured -Capability 'package-deployer' -Configuration @{ usePackageDeployer = $true }) | Should -BeTrue
            (Test-AlmSetupFeatureConfigured -Capability 'package-deployer' -Configuration @{ usePackageDeployer = $false }) | Should -BeFalse
            (Get-AlmConfigKeyCapability -Key 'staticAnalysis') | Should -Be 'static-analysis'
            (Test-AlmVersionProfileCapability -ProfileId 'current' -Capability 'static-analysis') | Should -BeTrue
            (Test-AlmVersionProfileCapability -ProfileId 'v1.37.1' -Capability 'static-analysis') | Should -BeFalse
            (Get-AlmVersionProfileFeatureLabel -Capability 'static-analysis') | Should -Be 'static analysis checks'
            (Test-AlmSetupFeatureConfigured -Capability 'static-analysis' -Configuration @{ staticAnalysis = @{ exclude = @('legacy/*') } }) | Should -BeTrue
            (Test-AlmSetupFeatureConfigured -Capability 'static-analysis' -Configuration @{}) | Should -BeFalse
            (Get-AlmCommandCapability -CommandName 'deployment-order show') | Should -Be 'deployment-order'
            (Get-AlmCommandCapability -CommandName 'deployment-order plan') | Should -Be 'deployment-order'
            (Test-AlmVersionProfileCapability -ProfileId 'current' -Capability 'deployment-order') | Should -BeTrue
            (Test-AlmVersionProfileCapability -ProfileId 'v1.37.1' -Capability 'deployment-order') | Should -BeFalse
            (Get-AlmVersionProfileFeatureLabel -Capability 'deployment-order') | Should -Be 'deployment ordering'
            (Test-AlmSetupFeatureConfigured -Capability 'deployment-order' -Configuration @{ data = @(@{ tableName = 'items'; dependsOn = @('phase:postImport') }) }) | Should -BeTrue
            (Test-AlmSetupFeatureConfigured -Capability 'deployment-order' -Configuration @{ hooks = @{ postDeploy = @(@{ name = 'final'; script = 'hooks/final.ps1' }) } }) | Should -BeTrue
            (Test-AlmSetupFeatureConfigured -Capability 'deployment-order' -Configuration @{ hooks = @{ postDeploy = @(@{ path = 'hooks/final.ps1' }) } }) | Should -BeFalse
            (Test-AlmSetupFeatureConfigured -Capability 'deployment-order' -Configuration @{ hooks = @{ afterUpgrade = @('hooks/after.ps1') } }) | Should -BeTrue
            (Test-AlmSetupFeatureConfigured -Capability 'deployment-order' -Configuration @{ hooks = @{ preImport = @() } }) | Should -BeFalse
            (Test-AlmSetupFeatureConfigured -Capability 'deployment-order' -Configuration @{ hooks = @{ postDeploy = @('hooks/post.ps1') } }) | Should -BeFalse
            (Test-AlmSetupFeatureConfigured -Capability 'deployment-order' -Configuration @{ modules = @(@{ path = 'infra/main.bicep'; dependsOn = @() }) }) | Should -BeTrue
            (Test-AlmSetupFeatureConfigured -Capability 'deployment-order' -Configuration @{ sharepointpnp = @{ sets = @(@{ name = 'core'; path = 'sharepoint/core'; dependsOn = @('data:items') }) } }) | Should -BeTrue
            (Test-AlmSetupFeatureConfigured -Capability 'deployment-order' -Configuration @{ classicPowerPagesSites = @(@{ name = 'portal'; path = 'pages/portal'; dependsOn = @('phase:customizationsPublished') }) }) | Should -BeTrue
            (Test-AlmSetupFeatureConfigured -Capability 'deployment-order' -Configuration @{ cmrApps = @(@{ key = 'app'; dependsOn = @('phase:sharePointDeployed') }) }) | Should -BeTrue
            (Test-AlmSetupFeatureConfigured -Capability 'deployment-order' -Configuration @{ solutions = @(@{ name = 'Core'; codeSites = @(@{ path = 'sites/portal'; dependsOn = @('phase:customizationsPublished') }) }) }) | Should -BeTrue
            (Test-AlmSetupFeatureConfigured -Capability 'deployment-order' -Configuration @{ data = @(@{ tableName = 'items'; dependsOn = @() }); hooks = @{ postDeploy = @('hooks/final.ps1') } }) | Should -BeFalse
            $oldOrderConfig = @{ data = @(@{ tableName = 'items'; dependsOn = @('phase:postImport') }) }
            @(Get-AlmUnsupportedConfigKey -Config $oldOrderConfig -VersionProfile (Resolve-AlmVersionProfile -Ref 'v1.37.1')) | Where-Object { $_.Key -eq 'deploymentOrder' } | Should -Not -BeNullOrEmpty
            @(Get-AlmUnsupportedConfigKey -Config $oldOrderConfig -VersionProfile (Resolve-AlmVersionProfile -Ref 'current')).Count | Should -Be 0
            $oldDataverseConfig = @{ requiresDataverse = $false; dataverseDependentModules = @('solutions') }
            @(Get-AlmUnsupportedConfigKey -Config $oldDataverseConfig -VersionProfile (Resolve-AlmVersionProfile -Ref 'v1.37.1') | Where-Object { $_.Capability -eq 'dataverse-requirement' }).Count | Should -BeGreaterOrEqual 1
            @(Get-AlmUnsupportedConfigKey -Config $oldDataverseConfig -VersionProfile (Resolve-AlmVersionProfile -Ref 'current')).Count | Should -Be 0
            (Get-SetupVersionCapabilityGateReason -VersionProfile (Resolve-AlmVersionProfile -Ref 'v1.37.1') -Capability @('deployment-order') -FeatureName 'Configure deployment order') | Should -Match 'deployment ordering.*not supported'
            (Get-SetupVersionCapabilityGateReason -VersionProfile (Resolve-AlmVersionProfile -Ref 'v1.37.1') -Capability @('dataverse-requirement') -FeatureName 'Configure Dataverse requirement') | Should -Match 'Dataverse requirement.*not supported'
            $dataverseGate = Get-AlmSetupVersionStepGate -VersionProfile (Resolve-AlmVersionProfile -Ref 'v1.37.1') -Capability @('dataverse-requirement') -FeatureName 'Configure Dataverse requirement' -Configuration @{ requiresDataverse = $false }
            $dataverseGate.Warning | Should -Match 'custom configuration in alm-config\.psd1'
            (Get-AlmCommandCapability -CommandName 'branch list') | Should -Be 'core'
            (Get-AlmVersionProfileAliases) | Should -Contain 'stable'
            $oldProfile = Resolve-AlmVersionProfile -Ref 'v1.26.1'
            $unsupportedKeys = @(Get-AlmUnsupportedConfigKey -Config @{ d365Apps = @(); sharepointpnp = @{}; provider = 'GitHub' } -VersionProfile $oldProfile)
            @($unsupportedKeys | ForEach-Object { $_.Key }) | Should -Contain 'd365Apps'
            @($unsupportedKeys | ForEach-Object { $_.Capability }) | Should -Contain 'sharepoint-pnp'
            @(Get-AlmUnsupportedConfigKey -Config @{} -VersionProfile @{ Supported = $false }).Count | Should -Be 0

            $supported = @(Get-AlmSupportedVersionProfiles)
            Mock Get-AlmSharedTemplateVersion { (Resolve-AlmVersionProfile -Ref "v$(Get-AlmLatestReleaseVersion)").TemplateVersion }
            $latestTag = "v$(Get-AlmLatestReleaseVersion)"
            $supported[-1].Label | Should -Be $latestTag
            $oldState = Resolve-AlmSetupVersionState -Ref 'v1.26.1'
            @($oldState.UpgradeOptions | ForEach-Object { $_.Label }) | Should -Be @($supported | Select-Object -Skip 1 | ForEach-Object { $_.Label })
            $oldState.UnsupportedFeatures | Should -Contain 'Dynamics 365 apps'
            $oldState.Warnings -join ' ' | Should -Match "optional upgrade to $([regex]::Escape($latestTag))"
            @((Resolve-AlmSetupVersionState -Ref 'main').UpgradeOptions).Count | Should -Be 0
            @((Resolve-AlmSetupVersionState -Ref 'mystery').UpgradeOptions).Count | Should -Be $supported.Count
            (Get-AlmSetupVersionSummary -VersionState $oldState) | Should -Match "optional upgrade to $([regex]::Escape($latestTag))"
            (Get-AlmSetupVersionSummary -VersionState (Resolve-AlmSetupVersionState -Ref 'mystery')) | Should -Match 'unsupported'
            $oldChoices = @(Get-AlmSetupVersionChoices -VersionState $oldState)
            $oldChoices[0].Label | Should -Be "Upgrade and pin to $latestTag (latest)"
            $oldChoices[0].Highlight | Should -BeTrue
            @($oldChoices | Where-Object { $_.Action -eq 'Keep' }) | Should -BeNullOrEmpty -Because 'this setup cannot generate files for v1.26.1'
            $floatingChoices = @(Get-AlmSetupVersionChoices -VersionState (Resolve-AlmSetupVersionState -Ref 'main'))
            $floatingChoices[0].Action | Should -Be 'KeepFloating'
            @($floatingChoices | Where-Object { $_.Action -eq 'Pin' } | ForEach-Object { $_.Ref }) | Should -Be @($latestTag)
            @(Get-AlmSetupVersionChoices -VersionState (Resolve-AlmSetupVersionState -Ref 'mystery')) | Where-Object { $_.Action -eq 'Keep' } | Should -BeNullOrEmpty
            (Get-SetupVersionCapabilityGateReason -VersionProfile (Resolve-AlmVersionProfile -Ref 'v1.26.1') -Capability @('d365-apps') -FeatureName 'Configure Dynamics 365 apps') | Should -Match 'not supported by ALM4Dataverse v1.26.1.*v1.37.1'
            (Get-SetupVersionCapabilityGateReason -VersionProfile (Resolve-AlmVersionProfile -Ref 'v1.37.1') -Capability @('d365-apps') -FeatureName 'Configure Dynamics 365 apps') | Should -Be ''
            (Get-SetupVersionCapabilityGateReason -VersionProfile (Resolve-AlmVersionProfile -Ref 'mystery') -Capability @('core') -FeatureName 'Setup') | Should -Match 'not recognized'
            (Test-AlmSetupFeatureConfigured -Capability 'd365-apps' -Configuration @{ d365Apps = @() }) | Should -BeFalse
            (Test-AlmSetupFeatureConfigured -Capability 'd365-apps' -Configuration @{ d365Apps = @(@{ uniqueName = 'CustomerService' }) }) | Should -BeTrue
            (Test-AlmSetupFeatureConfigured -Capability 'solution-check' -Configuration @{ solutionCheck = @{ enabled = $false } }) | Should -BeFalse
            (Test-AlmSetupFeatureConfigured -Capability 'solution-check' -Configuration @{ solutionCheck = @{ enabled = $true } }) | Should -BeTrue
            (Test-AlmSetupFeatureConfigured -Capability 'solution-check' -Configuration @{ solutionCheck = @{ failThreshold = 'High' } }) | Should -BeTrue
            (Test-AlmSetupFeatureConfigured -Capability 'solution-check' -Configuration @{ solutions = @(@{ name = 'Core'; solutionCheck = @{ enabled = $true } }) }) | Should -BeTrue
            (Test-AlmSetupFeatureConfigured -Capability 'sharepoint-pnp' -Configuration @{ sharepointpnp = @{ sets = @() } }) | Should -BeFalse
            (Test-AlmSetupFeatureConfigured -Capability 'sharepoint-pnp' -Configuration @{ sharepointpnp = @{ sets = @(@{ name = 'core'; path = 'sharepoint/core' }) } }) | Should -BeTrue
            (Test-AlmSetupFeatureConfigured -Capability 'classic-pages' -Configuration @{ classicPowerPagesSites = @() }) | Should -BeFalse
            (Test-AlmSetupFeatureConfigured -Capability 'classic-pages' -Configuration @{ classicPowerPagesSites = @(@{ name = 'Portal' }) }) | Should -BeTrue
            (Test-AlmSetupFeatureConfigured -Capability 'runner-configuration' -Configuration @{ runner = @{} }) | Should -BeFalse
            (Test-AlmSetupFeatureConfigured -Capability 'runner-configuration' -Configuration @{ runner = @{ GitHub = @{ default = @{ runsOn = @('self-hosted') } } } }) | Should -BeTrue
            (Test-AlmSetupFeatureConfigured -Capability 'hooks' -Configuration @{ hooks = @{ preExport = @(); postDeploy = @() } }) | Should -BeFalse
            (Test-AlmSetupFeatureConfigured -Capability 'hooks' -Configuration @{ hooks = @{ postDeploy = @('scripts/post.ps1') } }) | Should -BeTrue
            (Test-AlmSetupFeatureConfigured -Capability 'assets' -Configuration @{ assets = @('scripts') }) | Should -BeTrue
            (Test-AlmSetupFeatureConfigured -Capability 'infrastructure-modules' -Configuration @{ modules = @(@{ type = 'bicep' }) }) | Should -BeTrue
            (Test-AlmSetupFeatureConfigured -Capability 'configuration-data' -Configuration @{ data = @(@{ tableName = 'contact' }) }) | Should -BeTrue
            (Test-AlmSetupFeatureConfigured -Capability 'configuration-data' -Configuration @{ dataJobs = @{ maxParallel = 3 } }) | Should -BeTrue
            (Test-AlmSetupFeatureConfigured -Capability 'runtime-dependencies' -Configuration @{ nodeVersion = '22' }) | Should -BeTrue
            (Test-AlmSetupFeatureConfigured -Capability 'runtime-dependencies' -Configuration @{ scriptDependencies = @{} }) | Should -BeFalse
            (Test-AlmSetupFeatureConfigured -Capability 'environment-value-sources' -Configuration @{ environmentValueSources = @{ variables = @{ mode = 'repository' } } }) | Should -BeTrue
            (Test-AlmSetupFeatureConfigured -Capability 'environment-value-sources' -Configuration @{ environmentValueSources = @{} }) | Should -BeFalse
            (Test-AlmSetupFeatureConfigured -Capability 'playwright' -Configuration @{ playwright = @{ enabled = $true; accounts = @('maker') } }) | Should -BeTrue
            (Test-AlmSetupFeatureConfigured -Capability 'playwright' -Configuration @{ playwright = @{ enabled = $false; accounts = @() } }) | Should -BeFalse
            (Test-AlmSetupFeatureConfigured -Capability 'build-tuning' -Configuration @{ buildVersion = @{ default = '1.0'; branches = @{} }; export = @{ parallel = $true; maxParallel = 2 }; build = @{ parallel = $true; maxParallel = 2; versionCollisionGuard = $true } }) | Should -BeFalse
            (Test-AlmSetupFeatureConfigured -Capability 'build-tuning' -Configuration @{ buildVersion = @{ default = '2.0' } }) | Should -BeTrue
            (Test-AlmSetupFeatureConfigured -Capability 'build-tuning' -Configuration @{ build = @{ versionCollisionGuard = $false } }) | Should -BeTrue
            (Test-AlmSetupFeatureConfigured -Capability 'solution-mappings' -Configuration @{ solutions = @(@{ name = 'Core'; codeApps = @('code-apps/portal') }) }) | Should -BeTrue
            (Test-AlmSetupFeatureConfigured -Capability 'unknown' -Configuration @{}) | Should -BeFalse
            (Test-AlmSetupFeatureConfigured -Capability 'managed-identities' -Configuration @{ solutions = @(@{ name = 'Core' }) }) | Should -BeFalse
            (Test-AlmSetupFeatureConfigured -Capability 'managed-identities' -Configuration @{ solutions = @(@{ name = 'Core'; managedIdentities = @(@{ name = 'vault' }) }) }) | Should -BeTrue
            (Test-AlmSetupFeatureConfigured -Capability 'managed-identities' -Configuration @{ solutions = @(@{ name = 'Core'; managedIdentities = @() }) }) | Should -BeTrue
            (Test-AlmVersionProfileCapability -ProfileId 'v1.37.1' -Capability 'managed-identities') | Should -BeTrue
            (Test-AlmVersionProfileCapability -ProfileId 'v1.28.0' -Capability 'managed-identities') | Should -BeFalse
            $oldManagedConfig = @{ solutions = @(@{ name = 'Core'; managedIdentities = @(@{ name = 'vault' }) }) }
            @(Get-AlmUnsupportedConfigKey -Config $oldManagedConfig -VersionProfile (Resolve-AlmVersionProfile -Ref 'v1.28.0')) | Where-Object { $_.Key -eq 'solutions.managedIdentities' } | Should -Not -BeNullOrEmpty
            @(Get-AlmUnsupportedConfigKey -Config $oldManagedConfig -VersionProfile (Resolve-AlmVersionProfile -Ref 'v1.37.1')).Count | Should -Be 0
            $oldCleanupConfig = @{ solutions = @(@{ name = 'Core'; unmanagedCleanup = 'Delete' }) }
            @(Get-AlmUnsupportedConfigKey -Config $oldCleanupConfig -VersionProfile (Resolve-AlmVersionProfile -Ref 'v1.37.1')) | Where-Object { $_.Key -eq 'solutions.unmanagedCleanup' } | Should -Not -BeNullOrEmpty
            @(Get-AlmUnsupportedConfigKey -Config $oldCleanupConfig -VersionProfile (Resolve-AlmVersionProfile -Ref 'current')).Count | Should -Be 0
            (Get-AlmVersionProfileFeatureLabel -Capability 'managed-identities') | Should -Be 'managed identities'
            (Test-AlmVersionProfileCapability -ProfileId 'current' -Capability 'deployment-assurance') | Should -BeTrue
            (Test-AlmVersionProfileCapability -ProfileId 'v1.37.1' -Capability 'deployment-assurance') | Should -BeFalse
            (Get-AlmCommandCapability -CommandName 'assurance show') | Should -Be 'deployment-assurance'
            (Get-AlmConfigKeyCapability -Key 'deploymentAssurance') | Should -Be 'deployment-assurance'
            (Get-AlmVersionProfileFeatureLabel -Capability 'deployment-assurance') | Should -Be 'deployment assurance'
            (Get-SetupVersionCapabilityGateReason -VersionProfile (Resolve-AlmVersionProfile -Ref 'v1.37.1') -Capability @('deployment-assurance') -FeatureName 'Configure deployment assurance') | Should -Match 'deployment assurance.*not supported'
            (Test-AlmSetupFeatureConfigured -Capability 'deployment-assurance' -Configuration @{ deploymentAssurance = @{ preflight = $false; verification = $false; backup = @{ environments = @() } } }) | Should -BeFalse
            (Test-AlmSetupFeatureConfigured -Capability 'deployment-assurance' -Configuration @{ deploymentAssurance = @{ preflight = $true } }) | Should -BeTrue
            (Test-AlmSetupFeatureConfigured -Capability 'deployment-assurance' -Configuration @{ hooks = @{ postDeployVerification = @('verify.ps1') } }) | Should -BeTrue
            (Test-AlmVersionProfileCapability -ProfileId 'current' -Capability 'workarounds') | Should -BeTrue
            (Test-AlmVersionProfileCapability -ProfileId 'v1.37.1' -Capability 'workarounds') | Should -BeFalse
            (Get-AlmCommandCapability -CommandName 'workaround show') | Should -Be 'workarounds'
            (Get-AlmConfigKeyCapability -Key 'workarounds') | Should -Be 'workarounds'
            (Get-AlmVersionProfileFeatureLabel -Capability 'workarounds') | Should -Be 'build workarounds'
            (Get-SetupVersionCapabilityGateReason -VersionProfile (Resolve-AlmVersionProfile -Ref 'v1.37.1') -Capability @('workarounds') -FeatureName 'Configure build workarounds') | Should -Match 'build workarounds.*not supported'
            (Test-AlmSetupFeatureConfigured -Capability 'workarounds' -Configuration @{}) | Should -BeFalse
            (Test-AlmSetupFeatureConfigured -Capability 'workarounds' -Configuration @{ workarounds = @{ agentFileAttachmentPaths = $true } }) | Should -BeFalse
            (Test-AlmSetupFeatureConfigured -Capability 'workarounds' -Configuration @{ workarounds = @{ agentFileAttachmentPaths = $false } }) | Should -BeTrue
            $oldWorkaroundConfig = @{ workarounds = @{ agentFileAttachmentPaths = $false } }
            @(Get-AlmUnsupportedConfigKey -Config $oldWorkaroundConfig -VersionProfile (Resolve-AlmVersionProfile -Ref 'v1.37.1')).Key | Should -Contain 'workarounds'
            @(Get-AlmUnsupportedConfigKey -Config $oldWorkaroundConfig -VersionProfile (Resolve-AlmVersionProfile -Ref 'current')).Count | Should -Be 0
            $oldAssuranceConfig = @{ deploymentAssurance = @{ preflight = $true }; hooks = @{ postDeployVerification = @('verify.ps1') } }
            $oldAssuranceUnsupported = @(Get-AlmUnsupportedConfigKey -Config $oldAssuranceConfig -VersionProfile (Resolve-AlmVersionProfile -Ref 'v1.37.1'))
            @($oldAssuranceUnsupported | ForEach-Object { $_.Key }) | Should -Contain 'deploymentAssurance'
            @($oldAssuranceUnsupported | ForEach-Object { $_.Key }) | Should -Contain 'hooks.postDeployVerification'
            @(Get-AlmUnsupportedConfigKey -Config $oldAssuranceConfig -VersionProfile (Resolve-AlmVersionProfile -Ref 'current')).Count | Should -Be 0
            $oldState.UnsupportedFeatures | Should -Contain 'managed identities'
            (Resolve-AlmSetupVersionState -Ref 'v1.37.1').UnsupportedFeatures | Should -Not -Contain 'managed identities'
            $oldState28 = Resolve-AlmSetupVersionState -Ref 'v1.28.0'
            $oldState28.UnsupportedFeatures | Should -Contain 'managed identities'
            $plainGate = Get-AlmSetupVersionStepGate -VersionProfile (Resolve-AlmVersionProfile -Ref 'v1.26.1') -Capability @('d365-apps') -FeatureName 'Configure Dynamics 365 apps' -Configuration @{ d365Apps = @() }
            $plainGate.Reason | Should -Match 'not supported by ALM4Dataverse v1.26.1'
            $plainGate.Warning | Should -Be ''
            $configuredGate = Get-AlmSetupVersionStepGate -VersionProfile (Resolve-AlmVersionProfile -Ref 'v1.26.1') -Capability @('d365-apps') -FeatureName 'Configure Dynamics 365 apps' -Configuration @{ d365Apps = @(@{ uniqueName = 'CustomerService' }) }
            $configuredGate.Warning | Should -Match 'custom configuration in alm-config.psd1'
            $supportedGate = Get-AlmSetupVersionStepGate -VersionProfile (Resolve-AlmVersionProfile -Ref 'v1.37.1') -Capability @('d365-apps') -FeatureName 'Configure Dynamics 365 apps' -Configuration @{ d365Apps = @(@{ uniqueName = 'CustomerService' }) }
            $supportedGate.Reason | Should -Be ''
            $supportedGate.Warning | Should -Be ''
            (Get-AlmVersionProfileFeatureLabel -Capability 'unknown-capability') | Should -Be 'unknown-capability'
            $templateRepo = Join-Path $TestDrive ("caller-" + [guid]::NewGuid().ToString('n'))
            $null = New-Item -ItemType Directory -Path (Join-Path $templateRepo '.github/workflows') -Force
            Set-Content -LiteralPath (Join-Path $templateRepo '.github/workflows/BUILD.yml') "shared-template-version: '6'"
            (Get-AlmCallerTemplateVersion -RepositoryRoot $templateRepo) | Should -Be '6'
            (Get-AlmCallerTemplateVersion -RepositoryRoot (Join-Path $TestDrive 'missing-repo')) | Should -Be ''
            $skipState = Invoke-SetupVersionPreflight -Ref 'v1.26.1' -NonInteractive
            $skipState.Changed | Should -BeFalse
            Mock Select-FromMenu { 0 }
            $chosen = Invoke-SetupVersionPreflight -Ref 'v1.26.1'
            $chosen.Changed | Should -BeTrue
            $chosen.Ref | Should -Be "v$(Get-AlmLatestReleaseVersion)"
            $chosen.Action | Should -Be 'Upgrade'
            $keepChoice = Invoke-SetupVersionPreflight -Ref "v$(Get-AlmLatestReleaseVersion)"
            $keepChoice.Changed | Should -BeFalse
        }

        It 'does not prompt for a configured version when the repository has no configuration yet' {
            Mock Select-FromMenu { throw 'Unexpected version prompt.' }
            $unconfigured = Invoke-SetupVersionPreflight -Ref ''
            $unconfigured.Changed | Should -BeTrue
            $unconfigured.Ref | Should -Be 'main'
            $unconfigured.VersionState.Supported | Should -BeTrue
            $unconfigured.VersionState.Warnings.Count | Should -Be 0
        }

        It 'computes effective config and file hashes deterministically' {
            $effective = Get-Alm4dEffectiveConfig -Config @{ provider = 'GitHub'; solutions = @(@{ name = 'Core' }) }
            $effective.ContainsKey('provider') | Should -BeTrue
            (Get-Alm4dConfigFileHash -Text 'same') | Should -Be (Get-Alm4dConfigFileHash -Text 'same')
            (Get-Alm4dConfigFileHash -Text 'a') | Should -Not -Be (Get-Alm4dConfigFileHash -Text 'b')
        }
    }
}

Describe 'alm4d provider adapters in isolation' {
    InModuleScope 'Alm4Dataverse.Cli' {
        BeforeEach {
            $script:originalGh = $env:GH_TOKEN
            $script:originalGithub = $env:GITHUB_TOKEN
            $script:originalAz = $env:AZURE_DEVOPS_EXT_PAT
            $env:GH_TOKEN = 'env-token'
            $env:AZURE_DEVOPS_EXT_PAT = 'env-pat'
        }
        AfterEach {
            $env:GH_TOKEN = $script:originalGh
            $env:GITHUB_TOKEN = $script:originalGithub
            $env:AZURE_DEVOPS_EXT_PAT = $script:originalAz
        }

        It 'reads tokens from environment variables before invoking CLIs' {
            Get-Alm4dGitHubToken | Should -Be 'env-token'
            Get-Alm4dAzDoToken | Should -Be 'env-pat'
            $env:GH_TOKEN = ''
            $env:GITHUB_TOKEN = ''
            Mock Invoke-Alm4dProcess { [pscustomobject]@{ ExitCode = 1; StdOut = ''; StdErr = 'missing'; Available = $true } }
            Get-Alm4dGitHubToken -Optional | Should -BeNullOrEmpty
            { Get-Alm4dGitHubToken } | Should -Throw '*GitHub token*'
        }

        It 'resolves command shims before starting a provider CLI process' {
            Mock Get-Command { [pscustomobject]@{ Source = 'C:\Tools\az.cmd' } } -ParameterFilter { $Name -eq 'az' -and ($CommandType -contains 'Application') }
            Resolve-Alm4dProcessFilePath -FilePath 'az' | Should -Be 'C:\Tools\az.cmd'
            Resolve-Alm4dProcessFilePath -FilePath 'C:\Tools\az.cmd' | Should -Be 'C:\Tools\az.cmd'
            Resolve-Alm4dProcessFilePath -FilePath './az' | Should -Be './az'
        }

        It 'encodes Azure DevOps repository path segments without changing the URL shape' {
            Get-Alm4dRepositoryUrl -Descriptor @{ Mode = 'AzDo'; Organization = 'acme'; Project = 'ALM Project'; RepoName = 'Shared Repo' } |
                Should -Be 'https://dev.azure.com/acme/ALM%20Project/_git/Shared%20Repo'
            Get-Alm4dRepositoryUrl -Descriptor @{ Mode = 'AzDo'; Organization = 'acme'; Project = 'Platform'; RepoName = 'app' } |
                Should -Be 'https://dev.azure.com/acme/Platform/_git/app'
            Get-Alm4dRepositoryUrl -Descriptor @{ Mode = 'GitHub'; Owner = 'acme'; RepoName = 'app' } |
                Should -Be 'https://github.com/acme/app.git'
        }

        It 'creates pull requests for both providers' {
            Mock Invoke-Alm4dGitHubApi { return @{ number = 12; html_url = 'https://example.invalid/pr/12' } }
            Mock Invoke-Alm4dAzDoApi { return @{ pullRequestId = 9; _links = @{ web = @{ href = 'https://example.invalid/pr/9' } } } }
            $plan = @{ id = 'pln_test'; target = @{ provider = 'GitHub'; repository = 'acme/app'; owner = 'acme'; repoName = 'app'; organization = 'acme'; project = 'proj'; targetBranch = 'main' } }
            $publication = @{ targetBranch = 'main' }
            $github = New-Alm4dPullRequest -Plan $plan -Publication $publication -BranchName 'alm4d/test'
            $github.Number | Should -Be 12
            $plan.target.provider = 'azDO'
            $azdo = New-Alm4dPullRequest -Plan $plan -Publication $publication -BranchName 'alm4d/test'
            $azdo.Number | Should -Be 9
        }

        It 'updates and removes GitHub values, including create fallback and secret failures' {
            $script:ghCalls = [System.Collections.Generic.List[object]]::new()
            $script:ghVariableExists = $false
            Mock Invoke-Alm4dGitHubApi {
                param($Endpoint, $Method = 'GET', $Body, [switch]$Optional)
                $script:ghCalls.Add([pscustomobject]@{ Endpoint = $Endpoint; Method = $Method })
                if ($Method -eq 'GET') { if ($script:ghVariableExists) { return @{ name = 'VAR'; value = 'old' } } return $null }
                if ($Method -eq 'PATCH') { $script:ghVariableExists = $true; return $null }
                if ($Method -eq 'POST') { $script:ghVariableExists = $true; return @{} }
                if ($Method -eq 'DELETE') { $script:ghVariableExists = $false; return $null }
                return @{}
            }
            $target = @{ Provider = 'GitHub'; Repository = 'acme/app'; Owner = 'acme'; RepoName = 'app' }
            Set-Alm4dProviderValue -Target $target -Environment 'TEST' -Name 'VAR' -Value 'one'
            ($script:ghCalls | Where-Object { $_.Method -eq 'POST' }).Count | Should -Be 1
            Set-Alm4dProviderValue -Target $target -Environment 'TEST' -Name 'VAR' -Value 'two'
            ($script:ghCalls | Where-Object { $_.Method -eq 'PATCH' }).Count | Should -Be 1
            ($script:ghCalls | Where-Object { $_.Method -eq 'POST' }).Count | Should -Be 1
            Set-Alm4dProviderValue -Target $target -Environment 'TEST' -Name 'VAR' -Remove
            ($script:ghCalls | Where-Object { $_.Method -eq 'DELETE' }).Count | Should -Be 1
            Mock Invoke-Alm4dProcess { [pscustomobject]@{ ExitCode = 0; StdOut = ''; StdErr = ''; Available = $true } }
            Set-Alm4dProviderValue -Target $target -Environment 'TEST' -Name 'SECRET' -Value 'hidden' -Secret $true
            Mock Invoke-Alm4dProcess { [pscustomobject]@{ ExitCode = 1; StdOut = ''; StdErr = 'no scope'; Available = $true } }
            { Set-Alm4dProviderValue -Target $target -Environment 'TEST' -Name 'SECRET' -Value 'hidden' -Secret $true } | Should -Throw '*Could not set GitHub secret*'
        }

        It 'updates and removes Azure DevOps variable group values' {
            Mock Invoke-Alm4dAzDoApi {
                param($Organization, $Project, $Path, $Method = 'GET', $Body, [switch]$Optional, [switch]$OrganizationLevel)
                if ($Method -eq 'GET') {
                    if ($script:azHasGroup) { return @{ value = @(@{ id = 5; variables = @{ EXISTING = @{ value = 'x' } } }) } }
                    return @{ value = @() }
                }
                return @{}
            }
            $target = @{ Provider = 'azDO'; Organization = 'acme'; Project = 'proj'; Repository = 'acme/proj/app' }
            $script:azHasGroup = $false
            Set-Alm4dProviderValue -Target $target -Environment 'TEST' -Name 'NEW' -Value 'v'
            $script:azHasGroup = $true
            Set-Alm4dProviderValue -Target $target -Environment 'TEST' -Name 'NEW' -Remove
            Set-Alm4dProviderValue -Target $target -Environment 'TEST' -Name 'SECRET' -Value 'hidden' -Secret $true
            { Set-Alm4dProviderValue -Target @{ Provider = '' } -Environment 'TEST' -Name 'X' -Value 'v' } | Should -Throw '*GitHub, Azure DevOps or GitLab target*'
        }

        It 'handles dispatch and provider-query errors' {
            Mock Invoke-Alm4dGitHubApi { return @{ workflows = @() } }
            Mock Invoke-Alm4dAzDoApi { return @{ value = @() } }
            $plan = @{ target = @{ provider = 'GitHub'; repository = 'acme/app'; owner = 'acme'; repoName = 'app'; organization = 'acme'; project = 'proj'; branch = 'main'; defaultBranch = 'main'; mode = 'GitHub' } }
            $target = @{ Config = @{}; Path = '' }
            { Invoke-Alm4dPipelineDispatch -Plan $plan -Payload @{ operation = 'export'; branch = 'main' } -Target $target } | Should -Throw '*not found*'
            $plan.target.provider = 'azDO'
            { Invoke-Alm4dPipelineDispatch -Plan $plan -Payload @{ operation = 'export'; branch = 'main' } -Target $target } | Should -Throw '*was not found*'
            $plan.target.provider = 'Other'
            { Invoke-Alm4dPipelineDispatch -Plan $plan -Payload @{ operation = 'export'; branch = 'main' } -Target $target } | Should -Throw '*requires a GitHub, Azure DevOps or GitLab target*'
            { Invoke-Alm4dPipelineCancel -Plan $plan -Payload @{ runId = '1' } -Target $target } | Should -Throw '*requires a provider target*'
        }

        It 'validates provider queries and returns empty values when a group is absent' {
            Mock Invoke-Alm4dGitHubApi { return $null }
            Mock Invoke-Alm4dGraphApi { return @{ value = @(@{ id = '1'; appId = 'a'; displayName = 'deploy-test' }) } }
            $target = @{ Provider = 'GitHub'; Repository = 'acme/app'; Config = @{} }
            (Invoke-Alm4dProviderQuery -Target $target -Query @{ Kind = 'value'; Environment = 'TEST' }).values.Count | Should -Be 0
            (Invoke-Alm4dProviderQuery -Target $target -Query @{ Kind = 'identity'; Name = '' }).identities.Count | Should -Be 1
            { Invoke-Alm4dProviderQuery -Target $target -Query @{ Kind = 'identity'; Name = 'missing' } } | Should -Throw '*not found*'
            { Invoke-Alm4dProviderQuery -Target $target -Query @{ Kind = 'value'; Environment = '' } } | Should -Throw '*requires --environment*'
            { Invoke-Alm4dProviderQuery -Target $target -Query @{ Kind = 'other' } } | Should -Throw '*Unsupported provider query*'
            { Invoke-Alm4dProviderQuery -Target @{ Provider = '' } -Query @{ Kind = 'value'; Environment = 'TEST' } } | Should -Throw '*configured GitHub, Azure DevOps or GitLab target*'
        }

        It 'handles GitHub identity binding, secret rotation and shared actions' {
            Mock Invoke-Alm4dGraphApi {
                param($Path, $Method = 'GET', $Body, [switch]$Optional)
                if ($Path -like 'applications/*/addPassword') { return @{ secretText = 'new-secret-value' } }
                if ($Path -like "applications?*deploy-test*") { return @{ value = @(@{ id = 'object-1'; appId = 'app-1'; displayName = 'deploy-test' }) } }
                if ($Path -like 'applications?*') { return @{ value = @() } }
                if ($Path -eq 'applications' -and $Method -eq 'POST') { return @{ id = 'object-new'; appId = 'app-new' } }
                if ($Path -like 'servicePrincipals?*') { return @{ value = @() } }
                if ($Path -like 'applications/*/federatedIdentityCredentials?*') { return @{ value = @() } }
                return @{}
            }
            Mock Invoke-Alm4dGitHubApi { return @{} }
            Mock Invoke-Alm4dProcess { return [pscustomobject]@{ ExitCode = 0; StdOut = 'tenant-1'; StdErr = ''; Available = $true } }
            $plan = @{ id = 'pln_test'; target = @{ provider = 'GitHub'; repository = 'acme/app'; owner = 'acme'; repoName = 'app'; organization = 'acme'; project = 'proj'; branch = 'main'; defaultBranch = 'main'; mode = 'GitHub' } }
            $target = @{ Config = @{ repository = 'acme/shared'; ref = 'main' }; Path = '' }
            $bound = Invoke-Alm4dIdentityBind -Plan $plan -Payload @{ name = 'deploy-new'; environment = 'TEST'; serviceAccount = 'svc@example.com'; serviceAccountBusinessUnit = 'Contoso' } -Target $target
            $bound.AppId | Should -Be 'app-new'
            $bound.ServiceAccountBusinessUnit | Should -Be 'Contoso'
            Should -Invoke Invoke-Alm4dGraphApi -Times 1 -Exactly -ParameterFilter {
                $Method -eq 'POST' -and $Body.name -eq 'alm4d-acme__app-TEST' -and $Body.subject -eq 'repo:acme/app:environment:TEST'
            }
            Should -Invoke Invoke-Alm4dGitHubApi -Times 1 -Exactly -ParameterFilter {
                $Endpoint -eq 'repos/acme/app/environments/TEST/variables/DATAVERSESERVICEACCOUNTBUSINESSUNIT' -and
                $Method -eq 'PATCH' -and
                $Body.value -eq 'Contoso'
            }
            $cleared = Invoke-Alm4dIdentityBind -Plan $plan -Payload @{ name = 'deploy-new'; environment = 'TEST'; serviceAccount = 'svc@example.com'; serviceAccountBusinessUnit = ''; setServiceAccountBusinessUnit = $true } -Target $target
            $cleared.ServiceAccountBusinessUnit | Should -Be ''
            Should -Invoke Invoke-Alm4dGitHubApi -Times 1 -Exactly -ParameterFilter {
                $Endpoint -eq 'repos/acme/app/environments/TEST/variables/DATAVERSESERVICEACCOUNTBUSINESSUNIT' -and
                $Method -eq 'DELETE'
            }
            $azdoPlan = @{ target = @{ provider = 'azDO'; organization = 'acme'; project = 'proj'; repository = 'acme/app'; repoName = 'app'; owner = 'acme' } }
            $script:azdoBodies = [System.Collections.Generic.List[object]]::new()
            Mock Invoke-Alm4dAzDoApi {
                param($Organization, $Project, $Path, $Method = 'GET', $Body, [switch]$Optional, [switch]$OrganizationLevel)
                if ($Method -in @('POST', 'PUT')) {
                    $script:azdoBodies.Add($Body)
                    return @{}
                }
                if ($Path.StartsWith('distributedtask/variablegroups?groupName=')) {
                    return @{ value = @(@{ id = '7'; variables = @{ DataverseServiceAccountBusinessUnit = @{ value = 'Old' }; KEEP = @{ value = 'kept' } } }) }
                }
                if ($Path.StartsWith('distributedtask/variablegroups/')) {
                    return @{ id = '7'; variables = @{ DataverseServiceAccountBusinessUnit = @{ value = 'Old' }; KEEP = @{ value = 'kept' } } }
                }
                return @{}
            }
            $azdoBound = Invoke-Alm4dIdentityBind -Plan $azdoPlan -Payload @{ name = 'deploy-new'; environment = 'TEST'; serviceAccount = 'svc@example.com'; serviceAccountBusinessUnit = 'Contoso' } -Target $target
            $azdoBound.ServiceAccountBusinessUnit | Should -Be 'Contoso'
            Should -Invoke Invoke-Alm4dAzDoApi -Times 1 -Exactly -ParameterFilter {
                $Method -eq 'PUT' -and
                $Body.variables.DataverseServiceAccountBusinessUnit.value -eq 'Contoso'
            }
            $bodyCountBeforeClear = $script:azdoBodies.Count
            $null = Invoke-Alm4dIdentityBind -Plan $azdoPlan -Payload @{ name = 'deploy-new'; environment = 'TEST'; serviceAccount = 'svc@example.com'; serviceAccountBusinessUnit = ''; setServiceAccountBusinessUnit = $true } -Target $target
            $lastAzDoWrite = $script:azdoBodies | Select-Object -Skip $bodyCountBeforeClear | Select-Object -Last 1
            $lastAzDoWrite | Should -Not -BeNullOrEmpty
            $lastAzDoWrite.variables.ContainsKey('DataverseServiceAccountBusinessUnit') | Should -BeFalse
            $lastAzDoWrite.variables.ContainsKey('KEEP') | Should -BeTrue
            $ensure = Invoke-Alm4dPlanAction -Action @{ type = 'provider.environment.ensure'; payload = @{ environment = 'TEST'; dataverseUrl = 'https://example.crm.dynamics.com' } } -Plan $plan -Target $target -StateDir $TestDrive
            $ensure.Summary | Should -Match 'GitHub environment'
            $remove = Invoke-Alm4dPlanAction -Action @{ type = 'provider.environment.remove'; payload = @{ environment = 'TEST' } } -Plan $plan -Target $target -StateDir $TestDrive
            $remove.Summary | Should -Match 'Removed GitHub environment'
            { Invoke-Alm4dPlanAction -Action @{ type = 'shared.repository.backup'; payload = @{ branch = 'main' } } -Plan $plan -Target $target -StateDir $TestDrive } | Should -Throw '*not implemented*'
            { Invoke-Alm4dPlanAction -Action @{ type = 'shared.repository.update'; payload = @{ strategy = 'rebase' } } -Plan $plan -Target $target -StateDir $TestDrive } | Should -Throw '*fast-forward*'
            { Invoke-Alm4dPlanAction -Action @{ type = 'repository.generate'; payload = @{} } -Plan $plan -Target $target -StateDir $TestDrive } | Should -Throw '*generation is not available*'
            $rotated = Invoke-Alm4dPlanAction -Action @{ type = 'provider.identity.secret.rotate'; payload = @{ name = 'deploy-test'; environment = 'TEST' } } -Plan $plan -Target $target -StateDir $TestDrive
            $rotated.Summary | Should -Match 'Rotated the client secret'
            { Invoke-Alm4dPlanAction -Action @{ type = 'provider.identity.secret.rotate'; payload = @{ name = 'deploy-test' } } -Plan $plan -Target $target -StateDir $TestDrive } | Should -Throw '*requires --environment*'
        }

        It 'builds guided setup invocations for both providers and delegates from the setup command' {
            $shared = Join-Path $TestDrive ("setup-shared-" + [guid]::NewGuid().ToString('n'))
            $null = New-Item -ItemType Directory -Path $shared -Force
            $config = @"
@{
    provider = '${Provider}'
    repository = 'acme/shared'
    ref = 'stable'
    branches = @{ main = @{ developmentEnvironment = 'Dev-main' } }
}
"@
            [System.IO.File]::WriteAllText((Join-Path $shared 'alm-config.psd1'), $config)
            & git -C $shared init --quiet | Out-Null
            $remoteUrl = if ($Provider -eq 'GitHub') { 'https://github.com/acme/app.git' } else { 'https://dev.azure.com/acme/MyProject/_git/app' }
            & git -C $shared remote add origin $remoteUrl | Out-Null
            $script:setupCapture = $null
            Mock Get-Alm4dAzDoToken { 'test-azdo-token' }
            Mock Invoke-Alm4dSetupScript {
                param($ScriptPath, $Parameters)
                $script:setupCapture = @{ ScriptPath = $ScriptPath; Parameters = $Parameters; WorkingDirectory = (Get-Location).Path }
            }
            $originalLocation = (Get-Location).Path
            $noChoice = Invoke-Alm4dCli -Arguments @('setup', '--local', $shared, '--output', 'json') -StateDir (Join-Path $TestDrive ("state-" + [guid]::NewGuid().ToString('n')))
            $noChoice.ExitCode | Should -Be 6
            $noChoice.Envelope.errors[0].code | Should -Be 'floating_ref_choice_required'
            $result = Invoke-Alm4dCli -Arguments @('setup', '--apply-config', '--preview', '--console', '--keep-floating', '--local', $shared, '--output', 'json') -StateDir (Join-Path $TestDrive ("state-" + [guid]::NewGuid().ToString('n')))
            $result.ExitCode | Should -Be 0 -Because $(if ($result.Envelope.errors) { $result.Envelope.errors[0].message } else { 'no error' })
            $script:setupCapture.ScriptPath | Should -BeLike "*$($ProviderScript)"
            $script:setupCapture.WorkingDirectory | Should -Be ([System.IO.Path]::GetFullPath($shared))
            (Get-Location).Path | Should -Be $originalLocation
            $script:setupCapture.Parameters.ConfiguredSharedRepository | Should -Be 'acme/shared'
            $script:setupCapture.Parameters.ALM4DataverseRef | Should -Be 'stable'
            $script:setupCapture.Parameters.ApplyConfig | Should -BeTrue
            $script:setupCapture.Parameters.PreviewOnly | Should -BeTrue
            $script:setupCapture.Parameters.Console | Should -BeTrue
            if ($Provider -eq 'GitHub') { $script:setupCapture.Parameters.RepositoryFullName | Should -Be 'acme/app' }
            else {
                $script:setupCapture.Parameters.OrganizationName | Should -Be 'acme'
                $script:setupCapture.Parameters.ProjectName | Should -Be 'MyProject'
                $script:setupCapture.Parameters.RepositoryName | Should -Be 'app'
                $script:setupCapture.Parameters.AccessToken | Should -Be 'test-azdo-token'
            }
            $reportedParameters = $result.Envelope.data.parameters
            if ($Provider -eq 'azDO') {
                $reportedParameters.PSObject.Properties.Name | Should -Not -Contain 'AccessToken'
                ($result.Output -join "`n") | Should -Not -Match 'test-azdo-token'
            }

            $bad = Invoke-Alm4dCli -Arguments @('setup', '--preview', '--keep-floating', '--local', $shared, '--output', 'json') -StateDir (Join-Path $TestDrive ("state-" + [guid]::NewGuid().ToString('n')))
            $bad.ExitCode | Should -Be 2
            $bad.Envelope.errors[0].code | Should -Be 'preview_requires_apply_config'
        } -ForEach @(
            @{ Provider = 'GitHub'; ProviderScript = 'setup-github.ps1' }
            @{ Provider = 'azDO'; ProviderScript = 'setup-azdo.ps1' }
        )

        It 'pins a moving branch as part of setup when requested' {
            $repo = Join-Path $TestDrive ("setup-pin-" + [guid]::NewGuid().ToString('n'))
            $null = New-Item -ItemType Directory -Path $repo -Force
            Set-Content -LiteralPath (Join-Path $repo 'alm-config.psd1') "@{ provider = 'GitHub'; repository = 'acme/shared'; ref = 'main'; branches = @{ main = @{ developmentEnvironment = 'Dev-main' } } }" -NoNewline
            & git -C $repo init --quiet | Out-Null
            & git -C $repo remote add origin 'https://github.com/acme/app.git' | Out-Null
            Mock Get-AlmSharedTemplateVersion { (Resolve-AlmVersionProfile -Ref "v$(Get-AlmLatestReleaseVersion)").TemplateVersion }
            Mock Invoke-Alm4dSetupScript { param($ScriptPath, $Parameters) $null = $ScriptPath; $script:pinSetupCapture = $Parameters }
            $result = Invoke-Alm4dCli -Arguments @('setup', '--pin-to', "v$(Get-AlmLatestReleaseVersion)", '--yes', '--local', $repo, '--output', 'json') -StateDir (Join-Path $TestDrive ("state-" + [guid]::NewGuid().ToString('n')))
            $result.ExitCode | Should -Be 0 -Because $(if ($result.Envelope.errors) { $result.Envelope.errors[0].message } else { 'no error' })
            (Import-PowerShellDataFile -LiteralPath (Join-Path $repo 'alm-config.psd1')).ref | Should -Be 'main' -Because 'setup publishes the new version with the regenerated files'
            $script:pinSetupCapture.ALM4DataverseRef | Should -Be 'main'
            $script:pinSetupCapture.TargetRef | Should -Be "v$(Get-AlmLatestReleaseVersion)"

            $movingPin = Invoke-Alm4dCli -Arguments @('setup', '--pin-to', 'main', '--yes', '--local', $repo, '--output', 'json') -StateDir (Join-Path $TestDrive ("state-" + [guid]::NewGuid().ToString('n')))
            $movingPin.ExitCode | Should -Be 2
            $movingPin.Envelope.errors[0].code | Should -Be 'invalid_value'

            $applyPin = Invoke-Alm4dCli -Arguments @('setup', '--apply-config', '--pin-to', "v$(Get-AlmLatestReleaseVersion)", '--yes', '--local', $repo) -StateDir (Join-Path $TestDrive ("state-" + [guid]::NewGuid().ToString('n')))
            $applyPin.ExitCode | Should -Be 2
            $applyPin.Envelope.errors[0].message | Should -Match 'cannot be combined'
        }

        It 'fetches destination setup sources when an upgrade moves past the running checkout' {
            $repo = Join-Path $TestDrive ("setup-destination-" + [guid]::NewGuid().ToString('n'))
            $null = New-Item -ItemType Directory -Path $repo -Force
            Set-Content -LiteralPath (Join-Path $repo 'alm-config.psd1') "@{ provider = 'GitHub'; repository = 'acme/shared'; ref = 'v1.26.1'; branches = @{ main = @{ developmentEnvironment = 'Dev-main' } } }" -NoNewline
            & git -C $repo init --quiet | Out-Null
            & git -C $repo remote add origin 'https://github.com/acme/app.git' | Out-Null
            $destinationSource = Join-Path $TestDrive ("destination-source-" + [guid]::NewGuid().ToString('n'))
            $null = New-Item -ItemType Directory -Path $destinationSource -Force
            Set-Content -LiteralPath (Join-Path $destinationSource 'setup-github.ps1') -Value '# destination setup'
            $script:destinationSnapshot = $null
            $script:destinationSetup = $null
            Mock Get-AlmSharedTemplateVersion { '2' }
            Mock New-Alm4dRemoteSnapshot {
                param($Descriptor, $StateDir)
                $null = $StateDir
                $script:destinationSnapshot = $Descriptor
                return $destinationSource
            }
            Mock Invoke-Alm4dSetupScript {
                param($ScriptPath, $Parameters)
                $script:destinationSetup = @{ ScriptPath = $ScriptPath; Parameters = $Parameters }
            }
            $result = Invoke-Alm4dCli -Arguments @('setup', '--pin-to', 'v1.37.1', '--yes', '--local', $repo, '--output', 'json') -StateDir (Join-Path $TestDrive ("state-" + [guid]::NewGuid().ToString('n')))
            $result.ExitCode | Should -Be 0 -Because $(if ($result.Envelope.errors) { $result.Envelope.errors[0].message } else { 'no error' })
            $script:destinationSetup.ScriptPath | Should -Be (Join-Path $destinationSource 'setup-github.ps1')
            $script:destinationSetup.Parameters.ALM4DataverseRef | Should -Be 'v1.26.1'
            $script:destinationSetup.Parameters.TargetRef | Should -Be 'v1.37.1'
            $script:destinationSnapshot.Mode | Should -Be 'GitHub'
            $script:destinationSnapshot.Owner | Should -Be 'acme'
            $script:destinationSnapshot.RepoName | Should -Be 'shared'
            $script:destinationSnapshot.Ref | Should -Be 'v1.37.1'
        }

        It 'requires an explicit --pin-to upgrade when the configured profile is unknown' {
            $repo = Join-Path $TestDrive ("setup-unknown-" + [guid]::NewGuid().ToString('n'))
            $null = New-Item -ItemType Directory -Path $repo -Force
            Set-Content -LiteralPath (Join-Path $repo 'alm-config.psd1') "@{ provider = 'GitHub'; repository = 'acme/shared'; ref = 'mystery-release'; branches = @{ main = @{ developmentEnvironment = 'Dev-main' } } }" -NoNewline
            & git -C $repo init --quiet | Out-Null
            & git -C $repo remote add origin 'https://github.com/acme/app.git' | Out-Null
            Mock Get-AlmSharedTemplateVersion { (Resolve-AlmVersionProfile -Ref "v$(Get-AlmLatestReleaseVersion)").TemplateVersion }
            Mock Invoke-Alm4dSetupScript { param($ScriptPath, $Parameters) $null = $ScriptPath; $script:unknownSetupCapture = $Parameters }

            $blocked = Invoke-Alm4dCli -Arguments @('setup', '--local', $repo, '--output', 'json') -StateDir (Join-Path $TestDrive ("state-" + [guid]::NewGuid().ToString('n')))
            $blocked.ExitCode | Should -Be 4
            $blocked.Envelope.errors[0].code | Should -Be 'version_profile_unsupported'
            $blocked.Envelope.errors[0].hint | Should -Match '--pin-to'

            $upgrade = Invoke-Alm4dCli -Arguments @('setup', '--pin-to', "v$(Get-AlmLatestReleaseVersion)", '--yes', '--local', $repo, '--output', 'json') -StateDir (Join-Path $TestDrive ("state-" + [guid]::NewGuid().ToString('n')))
            $upgrade.ExitCode | Should -Be 0 -Because $(if ($upgrade.Envelope.errors) { $upgrade.Envelope.errors[0].message } else { 'no error' })
            (Import-PowerShellDataFile -LiteralPath (Join-Path $repo 'alm-config.psd1')).ref | Should -Be 'mystery-release' -Because 'setup publishes the new version with the regenerated files'
            $script:unknownSetupCapture.TargetRef | Should -Be "v$(Get-AlmLatestReleaseVersion)"
        }

        It 'prompts for an unknown profile upgrade choice in interactive mode' {
            $repo = Join-Path $TestDrive ("setup-unknown-prompt-" + [guid]::NewGuid().ToString('n'))
            $null = New-Item -ItemType Directory -Path $repo -Force
            Set-Content -LiteralPath (Join-Path $repo 'alm-config.psd1') "@{ provider = 'GitHub'; repository = 'acme/shared'; ref = 'mystery-release'; branches = @{ main = @{ developmentEnvironment = 'Dev-main' } } }" -NoNewline
            & git -C $repo init --quiet | Out-Null
            & git -C $repo remote add origin 'https://github.com/acme/app.git' | Out-Null
            Mock Get-AlmSharedTemplateVersion { (Resolve-AlmVersionProfile -Ref "v$(Get-AlmLatestReleaseVersion)").TemplateVersion }
            Mock Invoke-Alm4dSetupScript { param($ScriptPath, $Parameters) $null = $ScriptPath; $script:interactiveSetupCapture = $Parameters }
            Mock Read-Host { '1' }
            $result = Invoke-Alm4dCli -Arguments @('setup', '--yes', '--local', $repo) -StateDir (Join-Path $TestDrive ("state-" + [guid]::NewGuid().ToString('n')))
            $result.ExitCode | Should -Be 0 -Because $(if ($result.Envelope.errors) { $result.Envelope.errors[0].message } else { 'no error' })
            (Import-PowerShellDataFile -LiteralPath (Join-Path $repo 'alm-config.psd1')).ref | Should -Be 'mystery-release' -Because 'setup publishes the new version with the regenerated files'
            $script:interactiveSetupCapture.TargetRef | Should -Be "v$(Get-AlmLatestReleaseVersion)"
        }

        It 'offers an optional upgrade for a pinned older profile and supports explicit upgrade flags' {
            $repo = Join-Path $TestDrive ("setup-upgrade-" + [guid]::NewGuid().ToString('n'))
            $null = New-Item -ItemType Directory -Path $repo -Force
            Set-Content -LiteralPath (Join-Path $repo 'alm-config.psd1') "@{ provider = 'GitHub'; repository = 'acme/shared'; ref = 'v1.26.1'; branches = @{ main = @{ developmentEnvironment = 'Dev-main' } }; d365Apps = @(@{ uniqueName = 'CustomerService'; minimumVersion = '9.2.0' }) }" -NoNewline
            & git -C $repo init --quiet | Out-Null
            & git -C $repo remote add origin 'https://github.com/acme/app.git' | Out-Null
            Mock Get-AlmSharedTemplateVersion { (Resolve-AlmVersionProfile -Ref "v$(Get-AlmLatestReleaseVersion)").TemplateVersion }
            Mock Invoke-Alm4dSetupScript { param($ScriptPath, $Parameters) $null = $ScriptPath; $script:upgradeSetupCapture = $Parameters }
            Mock Read-Host { '1' }
            $interactive = Invoke-Alm4dCli -Arguments @('setup', '--yes', '--local', $repo) -StateDir (Join-Path $TestDrive ("state-" + [guid]::NewGuid().ToString('n')))
            $interactive.ExitCode | Should -Be 0 -Because $(if ($interactive.Envelope.errors) { $interactive.Envelope.errors[0].message } else { 'no error' })
            $upgradedConfig = Import-PowerShellDataFile -LiteralPath (Join-Path $repo 'alm-config.psd1')
            $upgradedConfig.ref | Should -Be 'v1.26.1'
            @($upgradedConfig.d365Apps).Count | Should -Be 1
            $script:upgradeSetupCapture.TargetRef | Should -Be "v$(Get-AlmLatestReleaseVersion)"

            $kept = Invoke-Alm4dCli -Arguments @('setup', '--no-input', '--yes', '--local', $repo) -StateDir (Join-Path $TestDrive ("state-" + [guid]::NewGuid().ToString('n')))
            $kept.ExitCode | Should -Be 4 -Because 'this setup would generate files that v1.26.1 rejects'
            $kept.Envelope.errors[0].code | Should -Be 'version_template_mismatch'

            $explicit = Invoke-Alm4dCli -Arguments @('setup', '--upgrade-to', "v$(Get-AlmLatestReleaseVersion)", '--yes', '--local', $repo) -StateDir (Join-Path $TestDrive ("state-" + [guid]::NewGuid().ToString('n')))
            $explicit.ExitCode | Should -Be 0 -Because $(if ($explicit.Envelope.errors) { $explicit.Envelope.errors[0].message } else { 'no error' })
            (Import-PowerShellDataFile -LiteralPath (Join-Path $repo 'alm-config.psd1')).ref | Should -Be 'v1.26.1' -Because 'setup publishes the new version with the regenerated files'
            $script:upgradeSetupCapture.TargetRef | Should -Be "v$(Get-AlmLatestReleaseVersion)"
        }

        It 'starts setup from the version on the default branch when changing it for <Mode>' -ForEach @(@{ Mode = '--local' }, @{ Mode = '--github' }) {
            $committed = Join-Path $TestDrive ("setup-committed-" + [guid]::NewGuid().ToString('n'))
            $null = New-Item -ItemType Directory -Path $committed -Force
            Set-Content -LiteralPath (Join-Path $committed 'alm-config.psd1') "@{ provider = 'GitHub'; repository = 'acme/shared'; ref = 'v1.57.1'; branches = @{ main = @{ developmentEnvironment = 'Dev-main' } } }" -NoNewline
            & git -C $committed init --quiet | Out-Null
            & git -C $committed remote add origin 'https://github.com/acme/app.git' | Out-Null
            $committedConfig = Import-PowerShellDataFile -LiteralPath (Join-Path $committed 'alm-config.psd1')
            $sourceCheck = Join-Path $script:Alm4dRepoRoot 'setup/common/alm-config-reading-and-settings.ps1'
            Mock Get-AlmSharedTemplateVersion { '15' }
            Mock New-Alm4dRemoteSnapshot { $committed }
            Mock Invoke-Alm4dApplyPlan { throw 'Nothing may be published before the user applies.' }
            Mock Invoke-Alm4dSetupScript {
                param($ScriptPath, $Parameters)
                # The real check that setup runs against the application's default branch.
                . $sourceCheck
                Assert-AlmConfiguredSetupSource -Configuration $committedConfig -Provider GitHub -Repository $Parameters.ConfiguredSharedRepository -Reference $Parameters.ALM4DataverseRef
                foreach ($name in $Parameters.Keys) { (Get-Command $ScriptPath).Parameters.Keys | Should -Contain $name }
                $script:committedCapture = $Parameters
            }
            $selector = if ($Mode -eq '--local') { $committed } else { 'acme/app' }
            $result = Invoke-Alm4dCli -Arguments @('setup', '--upgrade-to', 'v1.58.0', '--yes', $Mode, $selector) -StateDir (Join-Path $TestDrive ("state-" + [guid]::NewGuid().ToString('n')))
            $result.ExitCode | Should -Be 0 -Because $(if ($result.Envelope.errors) { $result.Envelope.errors[0].message } else { 'no error' })
            $script:committedCapture.ALM4DataverseRef | Should -Be 'v1.57.1'
            $script:committedCapture.TargetRef | Should -Be 'v1.58.0'
            Should -Invoke Invoke-Alm4dApplyPlan -Times 0 -Exactly
        }

        It 'uses the release tag, not a branch, for an Azure DevOps <Command>' -ForEach @(@{ Command = 'upgrade' }, @{ Command = 'pin' }) {
            $repo = Join-Path $TestDrive ("setup-azdo-" + [guid]::NewGuid().ToString('n'))
            $null = New-Item -ItemType Directory -Path $repo -Force
            Set-Content -LiteralPath (Join-Path $repo 'alm-config.psd1') "@{ provider = 'azDO'; repository = 'Shared'; ref = 'refs/tags/v1.57.1'; branches = @{ main = @{ developmentEnvironment = 'Dev-main' } } }" -NoNewline
            & git -C $repo init --quiet | Out-Null
            & git -C $repo remote add origin 'https://dev.azure.com/acme/proj/_git/app' | Out-Null
            Mock Get-AlmSharedTemplateVersion { '15' }
            Mock Get-Alm4dAzDoToken { 'synthetic-token' }
            Mock Invoke-Alm4dSetupScript { param($ScriptPath, $Parameters) $null = $ScriptPath; $script:azdoCapture = $Parameters }
            $state = Join-Path $TestDrive ("state-" + [guid]::NewGuid().ToString('n'))
            if ($Command -eq 'upgrade') {
                $result = Invoke-Alm4dCli -Arguments @('setup', '--upgrade-to', 'v1.58.0', '--yes', '--local', $repo) -StateDir $state
                $chosen = { $script:azdoCapture.TargetRef }
            }
            else {
                $result = Invoke-Alm4dCli -Arguments @('version', 'pin', 'v1.58.0', '--yes', '--local', $repo) -StateDir $state
                $chosen = { (Import-PowerShellDataFile -LiteralPath (Join-Path $repo 'alm-config.psd1')).ref }
            }
            $result.ExitCode | Should -Be 0 -Because $(if ($result.Envelope.errors) { $result.Envelope.errors[0].message } else { 'no error' })
            . (Join-Path $script:Alm4dRepoRoot 'setup/azdo/repository-setup-state.ps1')
            ConvertTo-AzDoRepositoryResourceRef -Ref (& $chosen) | Should -Be 'refs/tags/v1.58.0'
        }

        It 'does not regenerate files for a pinned release that would reject them' {
            $repo = Join-Path $TestDrive ("setup-apply-old-" + [guid]::NewGuid().ToString('n'))
            $null = New-Item -ItemType Directory -Path $repo -Force
            Set-Content -LiteralPath (Join-Path $repo 'alm-config.psd1') "@{ provider = 'GitHub'; repository = 'acme/shared'; ref = 'v1.57.1'; branches = @{ main = @{ developmentEnvironment = 'Dev-main' } } }" -NoNewline
            & git -C $repo init --quiet | Out-Null
            & git -C $repo remote add origin 'https://github.com/acme/app.git' | Out-Null
            Mock Invoke-Alm4dSetupScript { throw 'Setup must not start.' }
            $pin = Invoke-Alm4dCli -Arguments @('version', 'pin', 'v1.53.1', '--yes', '--local', $repo) -StateDir (Join-Path $TestDrive ("state-" + [guid]::NewGuid().ToString('n')))
            $pin.ExitCode | Should -Be 0
            $pin.Envelope.data.warnings -join ' ' | Should -Match "can't regenerate workflows and pipelines for 'v1.53.1'"
            $apply = Invoke-Alm4dCli -Arguments @('setup', '--apply-config', '--yes', '--local', $repo) -StateDir (Join-Path $TestDrive ("state-" + [guid]::NewGuid().ToString('n')))
            $apply.ExitCode | Should -Be 4
            $apply.Envelope.errors[0].code | Should -Be 'version_template_mismatch'
        }

        It 'leaves the configuration alone when <Option> <To> from <From> cannot work' -ForEach @(
            @{ From = 'v1.30.0'; Option = '--upgrade-to'; To = 'v1.27.0'; ExitCode = 2; Code = 'invalid_value' }
            @{ From = 'v99.0.0'; Option = '--upgrade-to'; To = 'v1.57.1'; ExitCode = 2; Code = 'invalid_value' }
            @{ From = 'v1.57.1'; Option = '--upgrade-to'; To = 'v1.57.0'; ExitCode = 2; Code = 'invalid_value' }
            @{ From = 'v1.26.1'; Option = '--upgrade-to'; To = 'main'; ExitCode = 2; Code = 'version_profile_unsupported' }
            @{ From = 'v1.26.1'; Option = '--upgrade-to'; To = 'v1.53.1'; ExitCode = 4; Code = 'version_template_mismatch' }
            @{ From = 'v1.57.1'; Option = '--pin-to'; To = 'v1.53.1'; ExitCode = 4; Code = 'version_template_mismatch' }
        ) {
            $repo = Join-Path $TestDrive ("setup-refused-" + [guid]::NewGuid().ToString('n'))
            $null = New-Item -ItemType Directory -Path $repo -Force
            Set-Content -LiteralPath (Join-Path $repo 'alm-config.psd1') "@{ provider = 'GitHub'; repository = 'acme/shared'; ref = '$From'; branches = @{ main = @{ developmentEnvironment = 'Dev-main' } } }" -NoNewline
            & git -C $repo init --quiet | Out-Null
            & git -C $repo remote add origin 'https://github.com/acme/app.git' | Out-Null
            Mock Invoke-Alm4dSetupScript { throw 'Setup must not start.' }
            $result = Invoke-Alm4dCli -Arguments @('setup', $Option, $To, '--yes', '--local', $repo) -StateDir (Join-Path $TestDrive ("state-" + [guid]::NewGuid().ToString('n')))
            $result.ExitCode | Should -Be $ExitCode -Because $result.Envelope.errors[0].message
            $result.Envelope.errors[0].code | Should -Be $Code
            (Import-PowerShellDataFile -LiteralPath (Join-Path $repo 'alm-config.psd1')).ref | Should -Be $From
        }

        It 'upgrades <From> to any newer release this setup can generate' -ForEach @(@{ From = 'main' }, @{ From = 'v1.26.1' }, @{ From = 'v1.30.0' }) {
            $repo = Join-Path $TestDrive ("setup-between-" + [guid]::NewGuid().ToString('n'))
            $null = New-Item -ItemType Directory -Path $repo -Force
            Set-Content -LiteralPath (Join-Path $repo 'alm-config.psd1') "@{ provider = 'GitHub'; repository = 'acme/shared'; ref = '$From'; branches = @{ main = @{ developmentEnvironment = 'Dev-main' } } }" -NoNewline
            & git -C $repo init --quiet | Out-Null
            & git -C $repo remote add origin 'https://github.com/acme/app.git' | Out-Null
            # v1.57.1 is not the newest release of its profile, so no list of upgrades names it.
            Mock Get-AlmSharedTemplateVersion { '15' }
            Mock Invoke-Alm4dSetupScript { param($ScriptPath, $Parameters) $null = $ScriptPath; $script:betweenCapture = $Parameters }
            $result = Invoke-Alm4dCli -Arguments @('setup', '--upgrade-to', 'v1.57.1', '--yes', '--local', $repo) -StateDir (Join-Path $TestDrive ("state-" + [guid]::NewGuid().ToString('n')))
            $result.ExitCode | Should -Be 0 -Because $(if ($result.Envelope.errors) { $result.Envelope.errors[0].message } else { 'no error' })
            $script:betweenCapture.TargetRef | Should -Be 'v1.57.1'
        }

        It 'authenticates remote snapshot fetches with the provider token' {
            $state = Join-Path $TestDrive ("state-" + [guid]::NewGuid().ToString('n'))
            $script:gitCalls = [System.Collections.Generic.List[object]]::new()
            Mock Get-Alm4dGitHubToken { 'test-token-value' }
            Mock Invoke-Alm4dProcess {
                param($FilePath, $Arguments, $WorkingDirectory, $InputText, $TimeoutMilliseconds)
                $null = $WorkingDirectory
                $null = $InputText
                $null = $TimeoutMilliseconds
                $argumentList = @($Arguments)
                $script:gitCalls.Add([pscustomobject]@{ FilePath = $FilePath; Arguments = $argumentList })
                if ($argumentList.Count -gt 1 -and $argumentList[0] -eq 'init') {
                    $null = New-Item -ItemType Directory -Path (Join-Path ([string]$argumentList[-1]) '.git') -Force
                }
                if ($argumentList -contains 'ls-remote') {
                    return [pscustomobject]@{ ExitCode = 0; StdOut = "ref: refs/heads/main`tHEAD`n"; StdErr = ''; Available = $true }
                }
                return [pscustomobject]@{ ExitCode = 0; StdOut = ''; StdErr = ''; Available = $true }
            }
            $descriptor = @{
                Mode = 'GitHub'; Provider = 'GitHub'; Repository = 'acme/private'; Owner = 'acme'; RepoName = 'private'
                Organization = 'acme'; Project = ''; Ref = 'main'
            }
            $snapshot = New-Alm4dRemoteSnapshot -Descriptor $descriptor -StateDir $state
            $expectedBasic = [Convert]::ToBase64String([System.Text.Encoding]::ASCII.GetBytes('x-access-token:test-token-value'))
            $configText = Get-Content -LiteralPath (Join-Path $snapshot '.git/config') -Raw
            $configText | Should -Match ([regex]::Escape("AUTHORIZATION: basic $expectedBasic"))
            @($script:gitCalls | Where-Object { (@($_.Arguments) -join ' ') -match ([regex]::Escape($expectedBasic)) -or (@($_.Arguments) -join ' ') -match 'test-token-value' }).Count | Should -Be 0
            @($script:gitCalls | Where-Object { @($_.Arguments) -contains 'config' }).Count | Should -Be 0
            $fetchIndex = -1
            for ($index = 0; $index -lt $script:gitCalls.Count; $index++) {
                if (@($script:gitCalls[$index].Arguments) -contains 'fetch') { $fetchIndex = $index; break }
            }
            $fetchIndex | Should -BeGreaterThan 0
            Clear-Alm4dGitAuthentication -RepositoryPath $snapshot
            (Get-Content -LiteralPath (Join-Path $snapshot '.git/config') -Raw) | Should -Not -Match 'AUTHORIZATION: basic'
            Remove-Item -LiteralPath $snapshot -Recurse -Force -ErrorAction SilentlyContinue
        }

        It 'authenticates remote publication fetches before downloading' {
            $state = Join-Path $TestDrive ("state-" + [guid]::NewGuid().ToString('n'))
            $script:publishGitCalls = [System.Collections.Generic.List[object]]::new()
            $script:publishAuthAtFetch = ''
            $script:publishCloneRoot = ''
            Mock Get-Alm4dGitHubToken { 'publish-token-value' }
            Mock Invoke-Alm4dProcess {
                param($FilePath, $Arguments, $WorkingDirectory, $InputText, $TimeoutMilliseconds)
                $null = $WorkingDirectory
                $null = $InputText
                $null = $TimeoutMilliseconds
                $argumentList = @($Arguments)
                $script:publishGitCalls.Add([pscustomobject]@{ FilePath = $FilePath; Arguments = $argumentList })
                if ($argumentList.Count -gt 1 -and $argumentList[0] -eq 'init') {
                    $script:publishCloneRoot = [string]$argumentList[-1]
                    $null = New-Item -ItemType Directory -Path (Join-Path $script:publishCloneRoot '.git') -Force
                }
                if ($argumentList -contains 'fetch' -and $script:publishCloneRoot) {
                    $configPath = Join-Path $script:publishCloneRoot '.git/config'
                    if (Test-Path -LiteralPath $configPath) { $script:publishAuthAtFetch = Get-Content -LiteralPath $configPath -Raw }
                }
                if ($argumentList -contains 'rev-parse' -and $argumentList -contains 'HEAD') {
                    return [pscustomobject]@{ ExitCode = 0; StdOut = ('b' * 40); StdErr = ''; Available = $true }
                }
                return [pscustomobject]@{ ExitCode = 0; StdOut = ''; StdErr = ''; Available = $true }
            }
            $publication = @{ mode = 'commit'; targetBranch = 'main'; branchName = 'main'; provider = 'GitHub'; repository = 'acme/app'; remoteUrl = 'https://github.com/acme/app.git' }
            $plan = @{
                id = 'pln_remote_publish_auth'
                target = @{ mode = 'GitHub'; provider = 'GitHub'; repository = 'acme/app'; owner = 'acme'; repoName = 'app'; organization = 'acme'; project = ''; branch = 'main'; defaultBranch = 'main'; commit = ('a' * 40); path = '' }
                files = @(@{ path = 'alm-config.psd1'; content = '@{}'; oldContent = ''; oldHash = ''; newHash = ''; existed = $false })
                actions = @(@{ type = 'repository.publish'; payload = @{ publication = $publication } })
            }
            $result = Publish-Alm4dRemoteFiles -Plan $plan -Publication $publication -StateDir $state
            $result.Published | Should -BeTrue
            $expectedBasic = [Convert]::ToBase64String([System.Text.Encoding]::ASCII.GetBytes('x-access-token:publish-token-value'))
            $script:publishAuthAtFetch | Should -Match ([regex]::Escape("AUTHORIZATION: basic $expectedBasic"))
            @($script:publishGitCalls | Where-Object { (@($_.Arguments) -join ' ') -match ([regex]::Escape($expectedBasic)) -or (@($_.Arguments) -join ' ') -match 'publish-token-value' }).Count | Should -Be 0
            @($script:publishGitCalls | Where-Object { @($_.Arguments) -contains 'config' }).Count | Should -Be 0
            @($script:publishGitCalls | Where-Object { @($_.Arguments) -contains 'clone' }).Count | Should -Be 0
            Test-Path -LiteralPath $script:publishCloneRoot | Should -BeFalse
        }

        It 'validates pipeline dispatch options and Azure DevOps operation polling' {
            { Assert-Alm4dPipelineDispatchOptions -Operation 'build' -ContextLabel 'build request' -Commit '1a2b3c4d' } | Should -Throw '*--commit*'
            { Assert-Alm4dPipelineDispatchOptions -Operation 'export' -ContextLabel 'export request' -Solutions @('Core') } | Should -Throw '*--solution*'
            { Assert-Alm4dPipelineDispatchOptions -Operation 'build' -ContextLabel 'build request' -BuildId '123' } | Should -Throw '*only for deploy*'
            { Assert-Alm4dPipelineDispatchOptions -Operation 'export' -ContextLabel 'export request' -Environment 'TEST' } | Should -Throw '*only for compare and deploy*'
            { Assert-Alm4dPipelineDispatchOptions -Operation 'deploy' -ContextLabel 'deploy request' -BuildId '123' -Environment 'TEST' } | Should -Not -Throw

            $script:operationPolls = 0
            Mock Invoke-Alm4dAzDoApi {
                param($Organization, $Project, $Path, $Method, $Body, [switch]$Optional, [switch]$OrganizationLevel)
                $null = @($Organization, $Project, $Path, $Method, $Body, $Optional, $OrganizationLevel)
                $script:operationPolls++
                if ($script:operationPolls -eq 1) { return @{ id = 'op-1'; status = 'inProgress'; url = 'https://dev.azure.com/acme/_apis/operations/op-1' } }
                return @{ id = 'op-1'; status = 'succeeded'; url = 'https://dev.azure.com/acme/_apis/operations/op-1' }
            }
            $completed = Wait-Alm4dAzDoOperation -Organization 'acme' -Operation @{ id = 'op-1'; status = 'queued'; url = 'https://dev.azure.com/acme/_apis/operations/op-1' } -PollIntervalMilliseconds 0
            $completed.status | Should -Be 'succeeded'
            $script:operationPolls | Should -Be 2
            { Wait-Alm4dAzDoOperation -Organization 'acme' -Operation @{ id = 'op-2'; status = 'failed'; url = 'https://dev.azure.com/acme/_apis/operations/op-2' } -PollIntervalMilliseconds 0 } | Should -Throw '*failed*'
            $immediate = Wait-Alm4dAzDoOperation -Organization 'acme' -Operation @{ id = 'project-id' } -PollIntervalMilliseconds 0
            $immediate.id | Should -Be 'project-id'
        }

        It 'rejects publish none for remote targets' {
            $target = @{ Mode = 'GitHub'; Provider = 'GitHub'; Repository = 'acme/app'; Branch = 'main'; DefaultBranch = 'main'; RemoteUrl = 'https://github.com/acme/app.git' }
            { Get-Alm4dPublicationForPlan -Context @{ Global = @{ Publish = 'none' } } -Target $target } | Should -Throw '*--publish none*'
            $local = Get-Alm4dPublicationForPlan -Context @{ Global = @{ Publish = 'none' } } -Target @{ Mode = 'Local'; Provider = 'GitHub'; Repository = 'acme/app'; Branch = 'main'; DefaultBranch = 'main'; RemoteUrl = '' }
            $local.Mode | Should -Be 'none'
        }

        It 'resolves safe planned file paths and Azure DevOps SSH remote URLs' {
            $root = Join-Path $TestDrive ("path-root-" + [guid]::NewGuid().ToString('n'))
            $null = New-Item -ItemType Directory -Path $root -Force
            $resolved = Resolve-Alm4dTargetFilePath -Root $root -RelativePath 'nested/alm-config.psd1'
            $resolved | Should -Be ([System.IO.Path]::GetFullPath((Join-Path $root 'nested/alm-config.psd1')))
            { Resolve-Alm4dTargetFilePath -Root $root -RelativePath '../escaped.psd1' } | Should -Throw '*parent-directory segment*'
            { Resolve-Alm4dTargetFilePath -Root $root -RelativePath ([System.IO.Path]::GetFullPath((Join-Path $TestDrive 'absolute.psd1'))) } | Should -Throw '*must be relative*'
            { Resolve-Alm4dTargetFilePath -Root $root -RelativePath '' } | Should -Throw '*must be relative*'

            $ssh = Get-Alm4dProviderFromGitUrl -Url 'git@ssh.dev.azure.com:v3/acme/My%20Project/app'
            $ssh.Provider | Should -Be 'azDO'
            $ssh.Organization | Should -Be 'acme'
            $ssh.Project | Should -Be 'My Project'
            $ssh.RepoName | Should -Be 'app'
            $ssh.Repository | Should -Be 'acme/My Project/app'
            $urlForm = Get-Alm4dProviderFromGitUrl -Url 'ssh://git@ssh.dev.azure.com/v3/acme/Platform/app.git'
            $urlForm.Provider | Should -Be 'azDO'
            $urlForm.Project | Should -Be 'Platform'
            $urlForm.RepoName | Should -Be 'app'
            (Get-Alm4dProviderFromGitUrl -Url 'https://github.com/acme/app.git').Provider | Should -Be 'GitHub'
            (Get-Alm4dProviderFromGitUrl -Url 'git@example.invalid:acme/app.git').Count | Should -Be 0
            { Get-Alm4dSecretValue -StateDir $root -Id '../../outside' } | Should -Throw '*not valid*'
        }

        It 'commits only planned files when publishing a local checkout' {
            $root = Join-Path $TestDrive ("publish-repo-" + [guid]::NewGuid().ToString('n'))
            $origin = Join-Path $TestDrive ("publish-origin-" + [guid]::NewGuid().ToString('n') + '.git')
            $null = New-Item -ItemType Directory -Path $root -Force
            $null = & git init --quiet -b main $root 2>&1
            $null = & git init --quiet --bare $origin 2>&1
            $null = & git -C $root config user.name 'Fixture'
            $null = & git -C $root config user.email 'fixture@example.invalid'
            $null = & git -C $root remote add origin $origin
            $initial = "@{`n    provider = 'GitHub'`n    repository = 'acme/shared'`n    ref = 'main'`n    branches = @{}`n    solutions = @()`n}`n"
            Set-Content -LiteralPath (Join-Path $root 'alm-config.psd1') -Value $initial -NoNewline
            $null = & git -C $root add -- alm-config.psd1
            $null = & git -C $root commit --quiet -m 'Initial'
            Set-Content -LiteralPath (Join-Path $root 'unrelated.txt') -Value 'unrelated' -NoNewline
            $null = & git -C $root add -- unrelated.txt
            $updated = $initial.Replace("branches = @{}", "branches = @{ main = @{ developmentEnvironment = 'Dev-main' } }")
            $publication = @{ mode = 'commit'; targetBranch = 'main'; branchName = 'main'; provider = 'GitHub'; repository = 'acme/app'; remoteUrl = '' }
            $plan = @{
                id = 'pln_publish_pathspec'
                target = @{ mode = 'Local'; path = $root }
                files = @(@{
                        path = 'alm-config.psd1'; content = $updated; oldContent = $initial
                        oldHash = (Get-Alm4dConfigFileHash -Text $initial); newHash = (Get-Alm4dConfigFileHash -Text $updated); existed = $true
                    })
                actions = @(@{ type = 'repository.publish'; payload = @{ publication = $publication } })
            }
            $result = Write-Alm4dPublishedFiles -Plan $plan -StateDir (Join-Path $TestDrive ("state-" + [guid]::NewGuid().ToString('n')))
            $result.Published | Should -BeTrue
            $committedNames = @(& git -C $root show --pretty=format: --name-only HEAD)
            $committedNames | Should -Contain 'alm-config.psd1'
            $committedNames | Should -Not -Contain 'unrelated.txt'
            (& git -C $root status --porcelain | Out-String) | Should -Match 'A  unrelated\.txt'
            $originFiles = @(& git -C $origin ls-tree -r --name-only refs/heads/main)
            $originFiles | Should -Contain 'alm-config.psd1'
            $originFiles | Should -Not -Contain 'unrelated.txt'
        }

        It 'covers completion and authentication session command branches' {
            $c1 = Invoke-Alm4dCli -Arguments @('completion', 'pwsh', '--output', 'json')
            $c1.ExitCode | Should -Be 0
            $c2 = Invoke-Alm4dCli -Arguments @('completion', 'bash', '--output', 'json')
            $c2.ExitCode | Should -Be 0
            $c3 = Invoke-Alm4dCli -Arguments @('completion', 'zsh', '--output', 'json')
            $c3.ExitCode | Should -Be 0
            $c4 = Invoke-Alm4dCli -Arguments @('completion', 'fish', '--output', 'json')
            $c4.ExitCode | Should -Be 0
            (Invoke-Alm4dCli -Arguments @('completion', 'bad', '--output', 'json')).ExitCode | Should -Be 2
            Mock Invoke-Alm4dProcess { return [pscustomobject]@{ ExitCode = 0; StdOut = 'ok'; StdErr = ''; Available = $true } }
            (Invoke-Alm4dCli -Arguments @('auth', 'login', '--provider', 'github', '--output', 'json')).ExitCode | Should -Be 0
            (Invoke-Alm4dCli -Arguments @('auth', 'login', '--provider', 'azdo', '--output', 'json')).ExitCode | Should -Be 0
            (Invoke-Alm4dCli -Arguments @('auth', 'logout', '--provider', 'github', '--output', 'json')).ExitCode | Should -Be 0
            (Invoke-Alm4dCli -Arguments @('auth', 'logout', '--provider', 'azdo', '--output', 'json')).ExitCode | Should -Be 0
            Mock Invoke-Alm4dProcess { return [pscustomobject]@{ ExitCode = 1; StdOut = ''; StdErr = 'failed'; Available = $true } }
            (Invoke-Alm4dCli -Arguments @('auth', 'login', '--provider', 'github', '--output', 'json')).ExitCode | Should -Be 3
            (Invoke-Alm4dCli -Arguments @('auth', 'login', '--provider', 'azdo', '--output', 'json')).ExitCode | Should -Be 3
            (Invoke-Alm4dCli -Arguments @('auth', 'logout', '--provider', 'github', '--output', 'json')).ExitCode | Should -Be 3
            (Invoke-Alm4dCli -Arguments @('auth', 'logout', '--provider', 'azdo', '--output', 'json')).ExitCode | Should -Be 3
        }
    }
}
