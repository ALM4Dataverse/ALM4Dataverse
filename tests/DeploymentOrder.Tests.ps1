BeforeAll {
    $repoRoot = Split-Path $PSScriptRoot -Parent
    . (Join-Path $repoRoot 'pipelines/scripts/common.ps1')
    . (Join-Path $repoRoot 'setup/setup-common.ps1')
    . (Join-Path $PSScriptRoot 'helpers/PesterMockHelpers.ps1')

    function New-TestWizardState {
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Builds an in-memory test fixture object; it does not change system state.')]
        param([hashtable]$Overrides = @{})
        $state = [pscustomobject]@{
            RepositoryRoot = ''
            DataEntries = @()
            Modules = [pscustomobject]@{ Modules = @(); ShapeError = '' }
            SharePointPnp = [pscustomobject]@{ SiteUrlEnvironmentVariable = 'SHAREPOINT_SITE_URL'; Sets = @() }
            ClassicPowerPagesSites = @()
            SolutionData = [pscustomobject]@{ Solutions = @() }
            CmrApps = @()
            Cmr = $null
            CmrChanged = $false
            ConfigurationSettings = [ordered]@{}
            AssetsAndHooks = [pscustomobject]@{ Assets = @(); Hooks = [ordered]@{} }
            DataEntriesChanged = $false
            ModulesChanged = $false
            SharePointPnpChanged = $false
            ClassicPowerPagesSitesChanged = $false
            DeploymentOrderChanged = $false
            AssetsAndHooksChanged = $false
        }
        foreach ($key in $Overrides.Keys) { $state.$key = $Overrides[$key] }
        return $state
    }
}

Describe 'Deployment dependency planner' {
    It 'resolves default phases and phase aliases' {
        @(Get-AlmDeploymentPhaseOrder | ForEach-Object Name) | Should -Be @(
            'preDeploy', 'preImport', 'postImport', 'dataMigrations', 'afterUpgrade', 'afterActivation',
            'afterPublish', 'beforeData', 'afterData', 'afterSharePoint', 'afterCmrApps', 'postDeploy', 'postDeploySettings'
        )
        (Get-AlmDeploymentPhaseRank -Phase 'afterData') | Should -Be 8
        (Get-AlmDeploymentPhase -Name ' solutionsStaged ').Name | Should -Be 'postImport'
        (Get-AlmDeploymentPhase -Name 'customizationsPublished').Name | Should -Be 'afterPublish'
        { Get-AlmDeploymentPhase -Name 'missing' } | Should -Throw '*Unknown deployment phase*'
        { Get-AlmDeploymentPhase -Name '' } | Should -Throw '*Unknown deployment phase*'
        (Get-AlmDeploymentHookPhase -Stage 'preSolutionImport') | Should -Be 'postImport'
        (Get-AlmDeploymentHookPhase -Stage 'postSolutionUpgrade') | Should -Be 'afterUpgrade'
        { Get-AlmDeploymentHookPhase -Stage 'preBuild' } | Should -Throw '*not part of Deployment*'
        (Get-AlmDeploymentKindDefinition -Kind 'CodeSite').DefaultPhase | Should -Be 'afterPublish'
        { Get-AlmDeploymentKindDefinition -Kind 'missing' } | Should -Throw '*Unknown deployment item kind*'
        (ConvertTo-AlmDeploymentStepReference -Reference ' module:infra\main.bicep ') | Should -Be 'module:infra/main.bicep'
        (ConvertTo-AlmDeploymentStepReference -Reference ' DATA:Items ') | Should -Be 'data:Items'
        (Get-AlmDeploymentItemStage -Config @{} -ItemId 'x' -DefaultStage 'solutionsUpgraded') | Should -Be 'afterUpgrade'
    }

    It 'places every configured item kind at its default phase and orders defaults' {
        $config = @{
            solutions = @(@{ name = 'Core'; codeSites = @('sites/portal') })
            modules = @(@{ type = 'bicep'; path = 'infra/main.bicep' })
            data = @(@{ tableName = 'first' }, @{ tableName = 'second' })
            sharepointpnp = @{ sets = @(@{ name = 'core-site'; path = 'sharepoint/core' }) }
            classicPowerPagesSites = @(@{ name = 'LegacyPortal'; path = 'pages/legacy' })
            cmrApps = @('11111111-1111-1111-1111-111111111111')
        }
        $plan = Get-AlmDeploymentPlan -Config $config
        $plan.ItemById['module:infra/main.bicep'].Slot | Should -Be 'preDeploy'
        $plan.ItemById['data:first'].Slot | Should -Be 'beforeData'
        $plan.ItemById['data:second'].Slot | Should -Be 'beforeData'
        $plan.ItemById['sharepoint:core-site'].Slot | Should -Be 'afterData'
        $plan.ItemById['codeSite:sites/portal'].Slot | Should -Be 'afterPublish'
        $plan.ItemById['classicSite:LegacyPortal'].Slot | Should -Be 'afterPublish'
        $plan.ItemById['cmrApp:11111111-1111-1111-1111-111111111111'].Slot | Should -Be 'afterSharePoint'
        @($plan.ItemById['data:second'].ResolvedDependsOn) | Should -Be @('data:first')
        @($plan.ItemsByPhase['beforeData'] | ForEach-Object Id) | Should -Be @('data:first', 'data:second')
        @($plan.ItemsByPhase['afterPublish'] | ForEach-Object Id) | Should -Be @('codeSite:sites/portal', 'classicSite:LegacyPortal')
        (Assert-AlmDeploymentPlan -Config $config).Items.Count | Should -Be 7
    }

    It 'moves items by explicit dependencies, phase anchors and solution milestones' {
        $config = @{
            solutions = @(@{ name = 'Core' }, @{ name = 'Other' })
            modules = @(@{ type = 'bicep'; path = 'infra/main.bicep'; dependsOn = @('phase:postImport', 'solution:Core') })
            data = @(
                @{ tableName = 'contoso_early'; dependsOn = @('solution:*') }
                @{ tableName = 'contoso_late'; dependsOn = @('phase:customizationsPublished') }
                @{ tableName = 'contoso_after_module'; dependsOn = @('module:infra/main.bicep') }
            )
            sharepointpnp = @{ sets = @(@{ name = 'site'; path = 'sharepoint/site'; dependsOn = @('data:contoso_late') }) }
            classicPowerPagesSites = @(@{ name = 'Classic'; path = 'pages/classic'; dependsOn = @('phase:contentUploaded') })
            cmrApps = @(@{ key = 'contacts'; dependsOn = @('sharepoint:site') })
        }
        $plan = Get-AlmDeploymentPlan -Config $config
        $plan.ItemById['module:infra/main.bicep'].Slot | Should -Be 'postImport'
        $plan.ItemById['data:contoso_early'].Slot | Should -Be 'postImport'
        $plan.ItemById['data:contoso_late'].Slot | Should -Be 'afterPublish'
        $plan.ItemById['data:contoso_after_module'].Slot | Should -Be 'postImport'
        $plan.ItemById['sharepoint:site'].Slot | Should -Be 'afterPublish'
        $plan.ItemById['classicSite:Classic'].Slot | Should -Be 'beforeData'
        $plan.ItemById['cmrApp:contacts'].Slot | Should -Be 'afterPublish'
        @($plan.ItemsByPhase['postImport'] | ForEach-Object Id) | Should -Be @('module:infra/main.bicep', 'data:contoso_early', 'data:contoso_after_module')
        @($plan.ItemsByPhase['afterPublish'] | ForEach-Object Id) | Should -Be @('data:contoso_late', 'sharepoint:site', 'cmrApp:contacts')
    }

    It 'expands collection wildcards and preserves same-phase dependency order' {
        $config = @{
            solutions = @(@{ name = 'Core' })
            data = @(
                @{ tableName = 'a' }
                @{ tableName = 'b'; dependsOn = @('data:*') }
            )
            modules = @(
                @{ type = 'bicep'; path = 'infra/second.bicep'; dependsOn = @('module:infra/first.bicep') }
                @{ type = 'bicep'; path = 'infra/first.bicep'; dependsOn = @('data:*', 'solution:*') }
            )
            sharepointpnp = @{ sets = @(@{ name = 'site-a'; path = 'sharepoint/a' }, @{ name = 'site-b'; path = 'sharepoint/b'; dependsOn = @('sharepoint:*') }) }
        }
        $plan = Get-AlmDeploymentPlan -Config $config
        @($plan.ItemById['data:b'].ResolvedDependsOn) | Should -Be @('data:a')
        @($plan.ItemsByPhase['beforeData'] | ForEach-Object Id) | Should -Be @('data:a', 'data:b', 'module:infra/first.bicep', 'module:infra/second.bicep')
        @($plan.ItemsByPhase['afterData'] | ForEach-Object Id) | Should -Be @('sharepoint:site-a', 'sharepoint:site-b')
        @($plan.ItemById['module:infra/first.bicep'].DependsOn) | Should -Be @('data:*', 'solution:*')
        @($plan.ItemById['module:infra/first.bicep'].ResolvedDependsOn | Sort-Object) | Should -Be @('data:a', 'data:b')
    }

    It 'normalizes qualified data dependencies and ignores deployment-only anchors during export resolution' {
        $entries = @(Get-AlmDataEntry -Config @{ data = @(
                    @{ tableName = 'base'; dependsOn = @('phase:postImport') }
                    @{ name = 'child'; tableName = 'detail'; dependsOn = @('data:base') }
                ) })
        @($entries[0].DependsOn) | Should -Be @('phase:postImport')
        @($entries[1].DependsOn) | Should -Be @('base')
        { Get-AlmDataEntry -Config @{ data = @(@{ tableName = 'base'; dependsOn = @('data:missing') }) } } |
            Should -Throw '*depends on unknown job*'
        { Get-AlmDataEntry -Config @{ data = @(@{ tableName = 'base'; dependsOn = @('data:*') }) } } |
            Should -Throw '*matches no configured deployment steps*'
        $names = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
        $null = $names.Add('first'); $null = $names.Add('second')
        @(Get-AlmDataJobDependencyList -DependsOn @('data:*', 'phase:postImport') -EntryName 'second' -EntryNames $names) | Should -Be @('first')
        { Get-AlmDataEntry -Config @{ data = @(
                    @{ tableName = 'first'; dependsOn = @('second') }
                    @{ tableName = 'second'; dependsOn = @('data:*') }
                ) } } | Should -Throw '*cycle*'
    }

    It 'orders hook wildcard dependencies within a stage and validates cycles before deployment' {
        $config = @{
            hooks = @{
                postDeploy = @(
                    'hooks/legacy.ps1'
                    @{ name = 'after-all'; script = 'hooks/all.ps1'; dependsOn = @('hook:*') }
                )
            }
        }
        $plan = Get-AlmDeploymentPlan -Config $config
        @($plan.Hooks | ForEach-Object Id | Select-Object -Unique).Count | Should -Be 2
        @(Get-AlmHookStageEntryOrder -Config $config -HookType 'postDeploy' | ForEach-Object { if ($_.Name) { $_.Name } else { $_.Script } }) |
            Should -Be @('hooks/legacy.ps1', 'after-all')

        $cyclic = @{
            hooks = @{
                postDeploy = @(
                    @{ name = 'after-all'; script = 'hooks/all.ps1'; dependsOn = @('hook:*') }
                    'hooks/legacy.ps1'
                )
            }
        }
        { Get-AlmDeploymentPlan -Config $cyclic } | Should -Throw '*unresolved dependencies*'
        Assert-AlmHookConfiguration -Config $config -Operation Deployment
    }

    It 'rejects invalid verification hook dependencies and cycles before deployment' {
        $verification = @{
            hooks = @{
                postDeployVerification = @(@{ name = 'verify'; script = 'hooks/verify.ps1'; dependsOn = @('phase:postDeploy') })
            }
        }
        { Get-AlmDeploymentPlan -Config $verification } | Should -Throw '*only depend on named hooks*'
        $cycle = @{
            hooks = @{
                postDeployVerification = @(
                    @{ name = 'first'; script = 'hooks/first.ps1'; dependsOn = @('second') }
                    @{ name = 'second'; script = 'hooks/second.ps1'; dependsOn = @('first') }
                )
            }
        }
        { Get-AlmDeploymentPlan -Config $cycle } | Should -Throw '*cycle*'
        $valid = @{
            hooks = @{
                postDeployVerification = @(
                    @{ name = 'first'; script = 'hooks/first.ps1'; dependsOn = @() }
                    @{ name = 'second'; script = 'hooks/second.ps1'; dependsOn = @('first') }
                )
            }
        }
        @(Get-AlmHookStageEntryOrder -Config $valid -HookType 'postDeployVerification' | ForEach-Object Name) | Should -Be @('first', 'second')
    }

    It 'rejects per-solution hook dependencies on milestones that complete after every solution runs' {
        $solutionConfig = @{ solutions = @(@{ name = 'Core' }, @{ name = 'Other' }) }
        $postImport = @{
            solutions = $solutionConfig.solutions
            hooks      = @{ postSolutionImport = @(@{ name = 'h'; script = 'hooks/h.ps1'; dependsOn = @('phase:postImport') }) }
        }
        { Get-AlmDeploymentPlan -Config $postImport } | Should -Throw '*per-solution hooks run before*'
        $solutionWildcard = @{
            solutions = $solutionConfig.solutions
            hooks      = @{ postSolutionImport = @(@{ name = 'h'; script = 'hooks/h.ps1'; dependsOn = @('solution:*') }) }
        }
        { Get-AlmDeploymentPlan -Config $solutionWildcard } | Should -Throw '*per-solution hooks run before*'
        $upgrade = @{
            solutions = $solutionConfig.solutions
            hooks      = @{ postSolutionUpgrade = @(@{ name = 'h'; script = 'hooks/h.ps1'; dependsOn = @('phase:afterUpgrade') }) }
        }
        { Get-AlmDeploymentPlan -Config $upgrade } | Should -Throw '*per-solution hooks run before*'
        $earlierMilestone = @{
            solutions = $solutionConfig.solutions
            hooks      = @{ postSolutionUpgrade = @(@{ name = 'h'; script = 'hooks/h.ps1'; dependsOn = @('phase:dataMigrations') }) }
        }
        (Get-AlmDeploymentPlan -Config $earlierMilestone).Hooks.Count | Should -Be 1
    }

    It 'trims classic site identifiers and rejects dependsOn on code apps' {
        $classicPlan = Get-AlmDeploymentPlan -Config @{ classicPowerPagesSites = @(@{ name = ' Portal '; path = 'pages/portal' }) }
        $classicPlan.ItemById.ContainsKey('classicSite:Portal') | Should -BeTrue
        $tempRoot = Join-Path ([System.IO.Path]::GetTempPath()) ("alm-code-site-path-" + [guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path (Join-Path $tempRoot 'app'), (Join-Path $tempRoot 'site') -Force | Out-Null
        try {
            { Get-SolutionCodeAppPath -Solution @{ name = 'S'; codeApps = @(@{ path = 'app'; dependsOn = @('phase:postDeploy') }) } -BaseDirectory $tempRoot } |
                Should -Throw '*unknown properties: dependsOn*'
            @(Get-SolutionCodeSitePath -Solution @{ name = 'S'; codeSites = @(@{ path = 'site'; dependsOn = @('phase:postDeploy') }) } -BaseDirectory $tempRoot).Count | Should -Be 1
        }
        finally {
            Remove-Item -LiteralPath $tempRoot -Recurse -Force -ErrorAction SilentlyContinue
        }
    }

    It 'deduplicates code sites across solutions and ignores unknown hook stages' {
        $duplicatePlan = Get-AlmDeploymentPlan -Config @{
            solutions = @(
                @{ name = 'Core'; codeSites = @('sites/portal') }
                @{ name = 'Other'; codeSites = @('sites/portal', 'sites/other') }
            )
            hooks = @{ futureStage = 5; postDeploy = @('hooks/post.ps1') }
        }
        @($duplicatePlan.Items | Where-Object Kind -eq 'codeSite' | ForEach-Object Id) | Should -Be @('codeSite:sites/portal', 'codeSite:sites/other')
        @($duplicatePlan.Hooks).Count | Should -Be 1
        $duplicatePlan.Hooks[0].Script | Should -Be 'hooks/post.ps1'
        $unknownState = New-TestWizardState -Overrides @{
            AssetsAndHooks = [pscustomobject]@{ Assets = @(); Hooks = [ordered]@{ preDeployy = 5; postDeploy = @('hooks/post.ps1') } }
        }
        @(Get-SetupDeploymentOrderIssue -WizardState $unknownState).Count | Should -Be 0

        $state = New-TestWizardState -Overrides @{
            ClassicPowerPagesSites = @(@{ name = ' Portal '; path = 'pages/portal'; dependsOn = @('phase:customizationsPublished') })
            SolutionData = [pscustomobject]@{ Solutions = @(
                    @{ name = 'Core'; codeSites = @('sites/portal') }
                    @{ name = 'Other'; codeSites = @('sites/portal', 'sites/other') }
                ) }
        }
        $targets = @(Get-SetupDeploymentOrderTargetFromWizardState -WizardState $state)
        @($targets | Where-Object Id -eq 'classicSite:Portal').Count | Should -Be 1
        @($targets | Where-Object Id -like 'codeSite:*').Count | Should -Be 2
        (Get-SetupDeploymentHookStageRank -Stage 'postdeploy') | Should -Be 13
    }

    It 'orders per-solution hook step rows around solution staging and upgrades' {
        $state = New-TestWizardState -Overrides @{
            SolutionData = [pscustomobject]@{ Solutions = @(@{ name = 'First' }, @{ name = 'Second' }) }
            AssetsAndHooks = [pscustomobject]@{
                Assets = @('hooks')
                Hooks  = [ordered]@{
                    preImport          = @('hooks/seed.ps1')
                    preSolutionImport  = @(@{ name = 'before-stage'; script = 'hooks/seed.ps1' })
                    postSolutionImport = @(@{ name = 'after-stage'; script = 'hooks/seed.ps1' })
                    postImport         = @('hooks/seed.ps1')
                    postSolutionUpgrade = @(@{ name = 'after-upgrade'; script = 'hooks/seed.ps1' })
                    afterUpgrade       = @('hooks/seed.ps1')
                }
            }
        }
        $plan = @(Get-SetupDeploymentOrderPlan -Targets @() -AssetsAndHooks $state.AssetsAndHooks -Solutions @('First', 'Second'))
        $steps = @($plan | ForEach-Object Step)
        $beforeStage = [array]::IndexOf($steps, 'Hook step: before-stage')
        $stage = [array]::IndexOf($steps, 'Stage solutions')
        $afterStage = [array]::IndexOf($steps, 'Hook step: after-stage')
        $postImportHook = [array]::IndexOf($steps, 'Hook: postImport')
        $upgrade = [array]::IndexOf($steps, 'Apply solution upgrades')
        $afterUpgrade = [array]::IndexOf($steps, 'Hook step: after-upgrade')
        $afterUpgradeHook = [array]::IndexOf($steps, 'Hook: afterUpgrade')
        $beforeStage | Should -BeLessThan $stage
        $stage | Should -BeLessThan $afterStage
        $afterStage | Should -BeLessThan $postImportHook
        $upgrade | Should -BeLessThan $afterUpgrade
        $afterUpgrade | Should -BeLessThan $afterUpgradeHook
        ($plan | Where-Object Step -eq 'Hook step: before-stage').RunsAt | Should -Be 'Before each solution is staged'
        ($plan | Where-Object Step -eq 'Hook step: after-stage').RunsAt | Should -Be 'After each solution is staged'
        ($plan | Where-Object Step -eq 'Hook step: after-upgrade').RunsAt | Should -Be 'After each managed solution upgrade'
    }

    It 'omits non-hook phase rows and places verification after post-deploy settings' {
        $state = New-TestWizardState -Overrides @{
            DataEntries = @(@{ tableName = 'late'; path = 'data/late'; dependsOn = @('phase:postDeploymentSettings') })
        }
        $targets = @(Get-SetupDeploymentOrderTargetFromWizardState -WizardState $state)
        $plan = @(Get-SetupDeploymentOrderPlan -Targets $targets -AssetsAndHooks $state.AssetsAndHooks -Solutions @())
        @($plan | Where-Object Step -eq 'Hook: afterCmrApps').Count | Should -Be 0
        @($plan | Where-Object Step -eq 'Hook: postDeploySettings').Count | Should -Be 0
        $steps = @($plan | ForEach-Object Step)
        [array]::IndexOf($steps, 'Verify managed identities') | Should -BeGreaterThan ([array]::IndexOf($steps, 'Configuration data: late'))
    }

    It 'trims SharePoint PnP set names for dependencies and identifiers' {
        New-Item -ItemType Directory -Path (Join-Path $TestDrive 'sharepoint/core') -Force | Out-Null
        $sets = @(Get-AlmSharePointPnpConfiguration -Config @{
                sharepointpnp = @{ sets = @(@{ name = ' core '; path = 'sharepoint/core' }) }
            } -BaseDirectory $TestDrive)
        $sets[0].Name | Should -Be 'core'

        $plan = Get-AlmDeploymentPlan -Config @{
            sharepointpnp = @{ sets = @(
                    @{ name = ' core '; path = 'sharepoint/core' }
                    @{ name = 'later'; path = 'sharepoint/later'; dependsOn = @('sharepoint:core') }
                ) }
        }
        $plan.ItemById['sharepoint:core'] | Should -Not -BeNullOrEmpty
        $plan.ItemById['sharepoint:later'].ResolvedDependsOn | Should -Be @('sharepoint:core')
        $state = New-TestWizardState -Overrides @{
            SharePointPnp = [pscustomobject]@{
                SiteUrlEnvironmentVariable = 'SHAREPOINT_SITE_URL'
                Sets = @(@{ name = ' core '; path = 'sharepoint/core'; dependsOn = @('phase:afterData') })
            }
        }
        $targets = @(Get-SetupDeploymentOrderTargetFromWizardState -WizardState $state)
        $targets[0].Id | Should -Be 'sharepoint:core'
    }

    It 'rejects invalid dependency shapes, references, cycles and unsafe moves' {
        { Get-AlmDeploymentPlan -Config @{ modules = @(@{ type = 'bicep'; path = 'm'; dependsOn = 5 }) } } | Should -Throw '*dependsOn must be a string or an array*'
        { Get-AlmDeploymentPlan -Config @{ modules = @(@{ type = 'bicep'; path = 'm'; dependsOn = @('') }) } } | Should -Throw '*dependsOn entries must be non-empty*'
        { Get-AlmDeploymentPlan -Config @{ modules = @(@{ type = 'bicep'; path = 'm'; dependsOn = @('module:missing') }) } } | Should -Throw '*unknown deployment step*'
        { Get-AlmDeploymentPlan -Config @{ modules = @(@{ type = 'bicep'; path = 'm'; dependsOn = @('phase:missing') }) } } | Should -Throw '*Unknown deployment phase*'
        { Get-AlmDeploymentPlan -Config @{ solutions = @(@{ name = 'S' }); modules = @(@{ type = 'bicep'; path = 'm'; dependsOn = @('solution:Missing') }) } } | Should -Throw '*does not match a configured solution*'
        { Get-AlmDeploymentPlan -Config @{ modules = @(@{ type = 'bicep'; path = 'm'; dependsOn = @('solution:*') }) } } | Should -Throw '*matches no configured solutions*'
        { Get-AlmDeploymentPlan -Config @{ data = @(@{ tableName = 'a'; dependsOn = @('data:*') }) } } | Should -Throw '*matches no configured deployment steps*'
        { Get-AlmDeploymentPlan -Config @{ modules = @(@{ type = 'bicep'; path = 'm'; dependsOn = @('module:*') }) } } | Should -Throw '*matches no configured deployment steps*'
        { Get-AlmDeploymentPlan -Config @{ data = @(@{ tableName = 'a'; dependsOn = @('phase:postImport') }); modules = @(@{ type = 'bicep'; path = 'm'; dependsOn = @('data:a') }); hooks = @{ postImport = @(@{ name = 'h'; script = 'h.ps1'; dependsOn = @('data:a') }) } } } | Should -Throw '*hooks run before items*'
        { Get-AlmDeploymentPlan -Config @{ solutions = @(@{ name = 'S' }); classicPowerPagesSites = @(@{ name = 'site'; path = 'p'; dependsOn = @('phase:postImport') }) } } | Should -Throw '*earliest allowed phase*'
        { Get-AlmDeploymentPlan -Config @{ data = @(@{ tableName = 'a'; dependsOn = @('module:m') }); modules = @(@{ type = 'bicep'; path = 'm'; dependsOn = @('data:a') }) } } | Should -Throw '*cycle*'
        $cross = @{ solutions = @(@{ name = 'S' }); data = @(@{ tableName = 'a'; dependsOn = @('hook:build') }); hooks = @{ postBuild = @(@{ name = 'build'; script = 'b.ps1' }) } }
        { Get-AlmDeploymentPlan -Config $cross } | Should -Throw '*different operation family*'
        { Get-AlmDeploymentPlan -Config @{ solutions = @(@{ name = 'S' }); data = @(@{ tableName = 'a'; dependsOn = @('phase:postDeploymentSettings') } ); hooks = @{ postDeploy = @(@{ name = 'h'; script = 'h.ps1'; dependsOn = @('data:a') }) } } } | Should -Throw '*hooks run before items*'
    }

    It 'validates hook entries and orders mixed legacy and named hooks' {
        $config = @{
            solutions = @(@{ name = 'S' })
            modules = @(@{ type = 'bicep'; path = 'm/main.bicep' })
            data = @(@{ tableName = 'items' })
            hooks = @{
                preImport = @(
                    'hooks/a.ps1'
                    @{ name = 'first'; script = 'hooks/b.ps1'; dependsOn = @() }
                    @{ name = 'second'; script = 'hooks/c.ps1'; dependsOn = @('first', 'phase:preImport', 'module:*') }
                )
                postDeploy = @(
                    @{ name = 'after'; script = 'hooks/d.ps1'; dependsOn = @('first') }
                    'hooks/e.ps1'
                )
            }
        }
        $normalized = Get-AlmNormalizedHookEntry -Config $config
        $normalized.Entries.Count | Should -Be 5
        $normalized.ByName['second'].DependsOn | Should -Be @('first', 'phase:preImport', 'module:*')
        @(Get-AlmHookStageEntryOrder -Config $config -HookType 'preImport' | ForEach-Object { if ($_.Name) { $_.Name } else { $_.Script } }) | Should -Be @('hooks/a.ps1', 'first', 'second')
        @(Get-AlmHookStageEntryOrder -Config $config -HookType 'postDeploy' | ForEach-Object { if ($_.Name) { $_.Name } else { $_.Script } }) | Should -Be @('after', 'hooks/e.ps1')
        @(Get-AlmHookStageEntryOrder -Config $config -HookType 'preDeploy').Count | Should -Be 0
        $plan = Get-AlmDeploymentPlan -Config $config
        $plan.ItemById['hook:first'].Operation | Should -Be 'Deployment'
        $explicitOrder = @{ hooks = @{ preDeploy = @(@{ name = 'later'; script = 'late.ps1'; dependsOn = @('first') }, @{ name = 'first'; script = 'first.ps1'; dependsOn = @() }) } }
        @(Get-AlmHookStageEntryOrder -Config $explicitOrder -HookType 'preDeploy' | ForEach-Object Name) | Should -Be @('first', 'later')
        Assert-AlmHookConfiguration -Config $config -Operation Deployment
        Assert-AlmHookConfiguration -Config $config -Operation Build

        { Get-AlmNormalizedHookEntry -Config @{ hooks = 'bad' } } | Should -Throw '*hooks must be a hashtable*'
        { Get-AlmNormalizedHookEntry -Config @{ hooks = @{ preDeploy = 5 } } } | Should -Throw '*script path or an array*'
        @((Get-AlmNormalizedHookEntry -Config @{ hooks = @{ preDeploy = @('', 'hooks/ok.ps1') } }).Entries).Count | Should -Be 1
        { Get-AlmNormalizedHookEntry -Config @{ hooks = @{ preDeploy = @(5) } } } | Should -Throw '*script path string or a hashtable*'
        { Get-AlmNormalizedHookEntry -Config @{ hooks = @{ preDeploy = @(@{ name = 's'; script = 'x.ps1'; extra = 1 }) } } } | Should -Throw '*unknown properties: extra*'
        { Get-AlmNormalizedHookEntry -Config @{ hooks = @{ preDeploy = @(@{ name = 'bad name'; script = 'x.ps1' }) } } } | Should -Throw '*name must start*'
        { Get-AlmNormalizedHookEntry -Config @{ hooks = @{ preDeploy = @(@{ name = 's'; script = '' }) } } } | Should -Throw '*non-empty script path*'
        { Get-AlmNormalizedHookEntry -Config @{ hooks = @{ preDeploy = @(@{ name = 's'; script = 'x.ps1'; dependsOn = 1 }) } } } | Should -Throw '*dependsOn must be a string or an array*'
        { Get-AlmNormalizedHookEntry -Config @{ hooks = @{ preDeploy = @(@{ name = 's'; script = 'x.ps1'; dependsOn = @('') }) } } } | Should -Throw '*dependsOn entries must not be empty*'
        { Get-AlmNormalizedHookEntry -Config @{ hooks = @{ preDeploy = @(@{ name = 's'; script = 'x.ps1' }, @{ name = 'S'; script = 'y.ps1' }) } } } | Should -Throw '*used more than once*'
        { Assert-AlmHookConfiguration -Config @{ hooks = @{ preBuild = @(@{ name = 'a'; script = 'a.ps1'; dependsOn = @('b') }, @{ name = 'b'; script = 'b.ps1'; dependsOn = @('a') }) } } -Operation Build } | Should -Throw '*cycle*'
        { Assert-AlmHookConfiguration -Config @{ hooks = @{ preBuild = @(@{ name = 'a'; script = 'a.ps1'; dependsOn = @('postBuild') }); postBuild = @(@{ name = 'postBuild'; script = 'b.ps1' }) } } -Operation Build } | Should -Throw '*later-stage*'
        { Assert-AlmHookConfiguration -Config @{ hooks = @{ preExport = @(@{ name = 'a'; script = 'a.ps1'; dependsOn = @('build') }); postBuild = @(@{ name = 'build'; script = 'b.ps1' }) } } -Operation Export } | Should -Throw '*different operation family*'
        { Assert-AlmHookConfiguration -Config @{ hooks = @{ preBuild = @(@{ name = 'a'; script = 'a.ps1'; dependsOn = @('phase:preDeploy') }) } } -Operation Build } | Should -Throw '*only depend on named hooks*'
        { Get-AlmHookStageEntryOrder -Config @{ hooks = @{ preDeploy = @(@{ name = 'a'; script = 'a.ps1'; dependsOn = @('a') }) } } -HookType 'preDeploy' } | Should -Throw '*itself*'
        $single = @{ hooks = @{ preDeploy = @{ name = 'one'; script = 'x.ps1' }; empty = @() } }
        (Get-AlmNormalizedHookEntry -Config $single).ByName['one'].Name | Should -Be 'one'
        (Get-AlmHookStageOrder -Operation Deployment) | Should -Contain 'postDeploy'
        { Get-AlmHookStageOrder -Operation Missing } | Should -Throw '*Unknown hook operation*'
        (Get-AlmHookStageRank -Stage 'preDeploy') | Should -Be 0
        { Get-AlmHookStageRank -Stage 'missing' } | Should -Throw '*Unknown hook stage*'
    }

    It 'ignores later hooks for dependency resolution but still validates them' {
        $blocking = @{ hooks = @{ preDeploy = @(@{ name = 'a'; script = 'a.ps1'; dependsOn = @('later') }); postImport = @(@{ name = 'later'; script = 'b.ps1' }) } }
        { Get-AlmDeploymentPlan -Config $blocking } | Should -Throw '*later-stage*'
    }
}

Describe 'Hook execution and optional deployment hooks' {
    BeforeEach {
        $script:tempRoot = Join-Path ([System.IO.Path]::GetTempPath()) ("alm-hook-order-" + [guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path $script:tempRoot -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $script:tempRoot 'a.ps1') -Value 'param($Context); $stepName = if ($Context.ContainsKey("StepName")) { [string]$Context.StepName } else { "" }; Add-Content -LiteralPath $env:ALM_HOOK_ORDER_LOG -Value "a:$($Context.HookType):${stepName}:$($Context.BaseDirectory)"'
        Set-Content -LiteralPath (Join-Path $script:tempRoot 'b.ps1') -Value 'param($Context); $stepName = if ($Context.ContainsKey("StepName")) { [string]$Context.StepName } else { "" }; Add-Content -LiteralPath $env:ALM_HOOK_ORDER_LOG -Value "b:$($Context.HookType):${stepName}"'
    }
    AfterEach {
        Remove-Item -LiteralPath $script:tempRoot -Recurse -Force -ErrorAction SilentlyContinue
    }

    It 'invokes legacy and named hooks with stage context and StepName' {
        $logPath = Join-Path $script:tempRoot 'events.log'
        $savedLog = $env:ALM_HOOK_ORDER_LOG
        $env:ALM_HOOK_ORDER_LOG = $logPath
        Push-Location $script:tempRoot
        try {
            $config = @{
                hooks = @{
                    preImport = @(
                        (Join-Path $script:tempRoot 'a.ps1')
                        @{ name = 'named-b'; script = (Join-Path $script:tempRoot 'b.ps1'); dependsOn = @() }
                    )
                }
            }
            Invoke-Hook -HookType 'preImport' -BaseDirectory $script:tempRoot -Config $config -LogContext:$false
            $events = @(Get-Content -LiteralPath $logPath)
            $events[0] | Should -Be "a:preImport::$($script:tempRoot)"
            $events[1] | Should -Be 'b:preImport:named-b'
        }
        finally {
            Pop-Location
            $env:ALM_HOOK_ORDER_LOG = $savedLog
        }
    }

    It 'fails missing legacy hook scripts and failing named hook scripts' {
        $config = @{ hooks = @{ preBuild = @('missing.ps1') } }
        { Invoke-Hook -HookType 'preBuild' -BaseDirectory $script:tempRoot -Config $config -LogContext:$false } | Should -Throw '*Hook script not found*'
        Set-Content -LiteralPath (Join-Path $script:tempRoot 'fail.ps1') -Value 'param($Context); throw "hook step failed"'
        $failing = @{ hooks = @{ preBuild = @(@{ name = 'fail-step'; script = (Join-Path $script:tempRoot 'fail.ps1') }) } }
        { Invoke-Hook -HookType 'preBuild' -BaseDirectory $script:tempRoot -Config $failing -LogContext:$false } | Should -Throw '*hook step failed*'
    }

    It 'invokes optional deployment hooks only when configured' {
        $script:optionalHookCalls = @()
        Mock Invoke-Hook { $script:optionalHookCalls += $HookType }
        Invoke-OptionalAlmDeploymentHook -HookType 'preImport' -BaseDirectory 'artifacts' -Config @{ hooks = @{} }
        Invoke-OptionalAlmDeploymentHook -HookType 'preImport' -BaseDirectory 'artifacts' -Config @{ hooks = @{ preImport = @('hooks/a.ps1') } }
        Invoke-OptionalAlmDeploymentHook -HookType 'preImport' -BaseDirectory 'artifacts' -Config @{ hooks = @{ preImport = 'hooks/a.ps1' } }
        Invoke-OptionalAlmDeploymentHook -HookType 'preImport' -BaseDirectory 'artifacts' -Config @{ hooks = @{ preImport = @{ name = 's'; script = 'hooks/a.ps1' } } }
        Invoke-OptionalAlmDeploymentHook -HookType 'preImport' -BaseDirectory 'artifacts' -Config @{ hooks = @{ preImport = @() } }
        Invoke-OptionalAlmDeploymentHook -HookType 'preImport' -BaseDirectory 'artifacts' -Config @{ hooks = @{ preImport = '' } }
        Invoke-OptionalAlmDeploymentHook -HookType 'preImport' -BaseDirectory 'artifacts' -Config @{ hooks = 'bad' }
        $script:optionalHookCalls.Count | Should -Be 3
    }
}

Describe 'Guided setup item dependencies and named hook steps' {
    BeforeAll {
        $script:tempRepo = Join-Path ([System.IO.Path]::GetTempPath()) ("alm-setup-order-" + [guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path (Join-Path $script:tempRepo 'hooks'), (Join-Path $script:tempRepo 'data/items') -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $script:tempRepo 'hooks/seed.ps1') -Value 'param($Context)'
        Set-Content -LiteralPath (Join-Path $script:tempRepo 'hooks/other.ps1') -Value 'param($Context)'
    }
    AfterAll {
        Remove-Item -LiteralPath $script:tempRepo -Recurse -Force -ErrorAction SilentlyContinue
    }

    It 'builds item targets from wizard state including all supported kinds' {
        $state = New-TestWizardState -Overrides @{
            DataEntries = @('contoso_item', @{ name = 'named'; tableName = 'other'; dependsOn = @('phase:solutionsStaged') })
            Modules = [pscustomobject]@{ Modules = @(@{ type = 'bicep'; path = 'infrastructure/main.bicep'; dependsOn = @('data:*') }, @{ type = 'terraform'; path = 'infrastructure/tf' }, @{ type = 'bicep'; path = '' }); ShapeError = '' }
            SharePointPnp = [pscustomobject]@{ SiteUrlEnvironmentVariable = 'SHAREPOINT_SITE_URL'; Sets = @(@{ name = 'core'; path = 'sharepoint/core'; dependsOn = @('data:named') }, @{ path = 'sharepoint/no-name' }) }
            ClassicPowerPagesSites = @(@{ name = 'Portal'; path = 'pages/portal'; dependsOn = @('phase:customizationsPublished') })
            SolutionData = [pscustomobject]@{ Solutions = @(@{ name = 'ContosoApp'; codeSites = @('sites/plain', @{ path = 'sites/dependent'; dependsOn = @('phase:customizationsPublished') }) }) }
            CmrApps = @('33333333-3333-3333-3333-333333333333', @{ key = 'portal'; dependsOn = @('phase:sharePointDeployed') })
        }
        $targets = @(Get-SetupDeploymentOrderTargetFromWizardState -WizardState $state)
        @($targets.Id) | Should -Contain 'data:contoso_item'
        @($targets.Id) | Should -Contain 'data:named'
        @($targets.Id) | Should -Contain 'module:infrastructure/main.bicep'
        @($targets.Id) | Should -Contain 'module:infrastructure/tf'
        @($targets.Id) | Should -Contain 'sharepoint:core'
        @($targets.Id) | Should -Contain 'classicSite:Portal'
        @($targets.Id) | Should -Contain 'codeSite:sites/plain'
        @($targets.Id) | Should -Contain 'codeSite:sites/dependent'
        @($targets.Id) | Should -Contain 'cmrApp:33333333-3333-3333-3333-333333333333'
        @($targets.Id) | Should -Contain 'cmrApp:portal'
        ($targets | Where-Object Id -eq 'module:infrastructure/main.bicep').DependsOn | Should -Be @('data:*')
        ($targets | Where-Object Id -eq 'codeSite:sites/dependent').DependsOn | Should -Be @('phase:customizationsPublished')
        ($targets | Where-Object Id -eq 'cmrApp:portal').DependsOn | Should -Be @('phase:sharePointDeployed')
        (Get-SetupDeploymentOrderDataName -Entry @{ fetchXml = '<fetch><entity name="contoso_queue" /></fetch>' }) | Should -Be 'contoso_queue'
        (Get-SetupDeploymentOrderDataName -Entry @{ fetchXml = '<bad' }) | Should -Be ''
        @(Get-SetupDeploymentOrderTargetFromWizardState -WizardState (New-TestWizardState)).Count | Should -Be 0
    }

    It 'rejects a bare hook name for a data job dependency and accepts the hook form' {
        $state = New-TestWizardState -Overrides @{
            RepositoryRoot = $script:tempRepo
            DataEntries    = @(@{ tableName = 'items'; dependsOn = @('seed') })
            AssetsAndHooks = [pscustomobject]@{
                Assets = @('hooks')
                Hooks  = [ordered]@{ preImport = @(@{ name = 'seed'; script = 'hooks/seed.ps1' }) }
            }
        }
        $targets = @(Get-SetupDeploymentOrderTargetFromWizardState -WizardState $state)
        $resolved = Get-SetupDeploymentOrderResolvedPlan -Targets $targets -AssetsAndHooks $state.AssetsAndHooks -Solutions @()
        ($resolved.Issues | Where-Object { $_.Severity -eq 'Error' }).Message -join ' ' |
            Should -Match "names a hook\. Use 'hook:seed'"

        $state.DataEntries = @(@{ tableName = 'items'; dependsOn = @('hook:seed') })
        $targets = @(Get-SetupDeploymentOrderTargetFromWizardState -WizardState $state)
        $resolved = Get-SetupDeploymentOrderResolvedPlan -Targets $targets -AssetsAndHooks $state.AssetsAndHooks -Solutions @()
        @($resolved.Issues | Where-Object { $_.Severity -eq 'Error' }).Count | Should -Be 0
        ($resolved.ItemsByPhase['preImport'] | ForEach-Object Id) | Should -Contain 'data:items'
    }

    It 'rejects a blank explicit data job name that the runtime rejects' {
        { Get-AlmDataEntry -Config @{ data = @(@{ tableName = 'items'; name = '' }) } } |
            Should -Throw '*name*non-empty string*'

        $state = New-TestWizardState -Overrides @{ DataEntries = @(@{ tableName = 'items'; name = '' }) }
        $targets = @(Get-SetupDeploymentOrderTargetFromWizardState -WizardState $state)
        $targets[0].Id | Should -Be 'data:items'
        $targets[0].EntryError | Should -Match "property 'name' must be a non-empty string"
        (Get-SetupDeploymentOrderIssue -WizardState $state).Message -join ' ' | Should -Match "property 'name' must be a non-empty string"
    }

    It 'builds effective plan rows, summaries and warnings with dependencies' {
        $state = New-TestWizardState -Overrides @{
            DataEntries = @(@{ tableName = 'items'; dependsOn = @('phase:solutionsStaged') })
            Modules = [pscustomobject]@{ Modules = @(@{ type = 'bicep'; path = 'infrastructure/main.bicep' }); ShapeError = '' }
            SharePointPnp = [pscustomobject]@{ SiteUrlEnvironmentVariable = 'SHAREPOINT_SITE_URL'; Sets = @(@{ name = 'core-site'; path = 'sharepoint/core-site'; dependsOn = @('data:items') }) }
            SolutionData = [pscustomobject]@{ Solutions = @(@{ name = 'ContosoApp' }) }
            AssetsAndHooks = [pscustomobject]@{
                Assets = @('hooks')
                Hooks  = [ordered]@{
                    preImport = @(@{ name = 'seed'; script = 'hooks/seed.ps1'; dependsOn = @('phase:preImport') }, @{ name = 'first'; script = 'hooks/other.ps1'; dependsOn = @() }, 'hooks/seed.ps1')
                    postBuild = @(@{ name = 'build-step'; script = 'hooks/seed.ps1' })
                }
            }
        }
        $targets = @(Get-SetupDeploymentOrderTargetFromWizardState -WizardState $state)
        $resolved = Get-SetupDeploymentOrderResolvedPlan -Targets $targets -AssetsAndHooks $state.AssetsAndHooks -Solutions @('ContosoApp')
        @($resolved.Issues).Count | Should -Be 0
        @($resolved.ItemsByPhase['postImport'] | ForEach-Object Id) | Should -Be @('data:items', 'sharepoint:core-site')
        @($resolved.ItemsByPhase['afterData']).Count | Should -Be 0
        $plan = @(Get-SetupDeploymentOrderPlan -Targets $targets -AssetsAndHooks $state.AssetsAndHooks -Solutions @('ContosoApp'))
        ($plan | Where-Object Step -eq 'Hook step: seed').Position | Should -Be 'Custom'
        ($plan | Where-Object Step -eq 'Hook step: seed').WaitsFor | Should -Be 'phase:preImport'
        ($plan | Where-Object Step -eq 'Configuration data: items').Position | Should -Be 'Custom'
        ($plan | Where-Object Step -eq 'SharePoint PnP templates: core-site').Type | Should -Be 'SharePoint PnP'
        (Get-SetupDeploymentOrderSummary -WizardState $state) | Should -Match '2 item dependency override'
        (Get-SetupDeploymentOrderSummary -WizardState $state) | Should -Match '3 named hook step'
        (Get-SetupDeploymentOrderSummary -WizardState (New-TestWizardState)) | Should -Be 'Default deployment order'
        (Get-SetupDeploymentOrderWarning -WizardState $state) | Should -Be ''
        $broken = New-TestWizardState -Overrides @{ DataEntries = @(@{ tableName = 'a'; dependsOn = @('module:missing') }) }
        (Get-SetupDeploymentOrderWarning -WizardState $broken) | Should -Match 'Fix 1 deployment order issue'
        @(Get-SetupDeploymentOrderNamedHookEntry -AssetsAndHooks $null).Count | Should -Be 0
        @(Get-SetupDeploymentPhaseOrder).Count | Should -Be 13
        (Resolve-SetupDeploymentOrderStage -Name ' solutionsStaged ').Name | Should -Be 'postImport'
        (Resolve-SetupDeploymentOrderStage -Name '') | Should -Be $null
        (Resolve-SetupDeploymentOrderStage -Name 'missing') | Should -Be $null
        (Get-SetupDeploymentHookStageName) | Should -Contain 'afterSharePoint'
    }

    It 'validates item dependencies, hook references, cycles and safety rules in setup' {
        $valid = New-TestWizardState -Overrides @{
            DataEntries = @(@{ tableName = 'items'; dependsOn = @('phase:postImport') })
            Modules = [pscustomobject]@{ Modules = @(@{ type = 'bicep'; path = 'infrastructure/main.bicep'; dependsOn = @('data:items') }); ShapeError = '' }
            SharePointPnp = [pscustomobject]@{ SiteUrlEnvironmentVariable = 'SHAREPOINT_SITE_URL'; Sets = @(@{ name = 'core'; path = 'sharepoint/core'; dependsOn = @('data:*') }) }
            ClassicPowerPagesSites = @(@{ name = 'Portal'; path = 'pages/portal'; dependsOn = @('phase:customizationsPublished') })
            SolutionData = [pscustomobject]@{ Solutions = @(@{ name = 'ContosoApp' }) }
            AssetsAndHooks = [pscustomobject]@{
                Assets = @('hooks')
                Hooks  = [ordered]@{
                    preImport = @('hooks/seed.ps1', @{ name = 'seed'; script = 'hooks/other.ps1'; dependsOn = @('phase:preImport') })
                    postDeploy = @(@{ name = 'verify'; script = 'hooks/seed.ps1'; dependsOn = @('seed', 'data:items') })
                }
            }
        }
        @(Get-SetupDeploymentOrderIssue -WizardState $valid -RepositoryRoot $script:tempRepo -DataPath @('data/items')).Count | Should -Be 0
        @(Get-SetupDeploymentAssetAndHookIssue -RepositoryRoot $script:tempRepo -Configuration $valid.AssetsAndHooks -DataPath @('data/items')).Count | Should -Be 0

        $shape = New-TestWizardState -Overrides @{ DataEntries = @(@{ tableName = 'items'; dependsOn = 5 }) }
        (Get-SetupDeploymentOrderIssue -WizardState $shape).Message -join ' ' | Should -Match 'dependsOn must be a string or an array'

        $unknown = New-TestWizardState -Overrides @{ DataEntries = @(@{ tableName = 'items'; dependsOn = @('module:missing') }) }
        (Get-SetupDeploymentOrderIssue -WizardState $unknown).Message -join ' ' | Should -Match 'unknown deployment step'

        $cycle = New-TestWizardState -Overrides @{
            DataEntries = @(@{ tableName = 'items'; dependsOn = @('module:m') })
            Modules = [pscustomobject]@{ Modules = @(@{ type = 'bicep'; path = 'm'; dependsOn = @('data:items') }); ShapeError = '' }
        }
        (Get-SetupDeploymentOrderIssue -WizardState $cycle).Message -join ' ' | Should -Match 'cycle'

        $early = New-TestWizardState -Overrides @{
            SolutionData = [pscustomobject]@{ Solutions = @(@{ name = 'S' }) }
            ClassicPowerPagesSites = @(@{ name = 'Portal'; path = 'pages/portal'; dependsOn = @('phase:postImport') })
        }
        (Get-SetupDeploymentOrderIssue -WizardState $early).Message -join ' ' | Should -Match 'earliest allowed phase'

        $hookIssue = New-TestWizardState -Overrides @{
            DataEntries = @(@{ tableName = 'items'; dependsOn = @('hook:missing') })
            AssetsAndHooks = [pscustomobject]@{ Assets = @(); Hooks = [ordered]@{ preImport = @(@{ name = 'h'; script = 'h.ps1' }) } }
        }
        (Get-SetupDeploymentOrderIssue -WizardState $hookIssue).Message -join ' ' | Should -Match 'unknown hook'

        $cross = New-TestWizardState -Overrides @{
            AssetsAndHooks = [pscustomobject]@{ Assets = @(); Hooks = [ordered]@{ preDeploy = @(@{ name = 'a'; script = 'a.ps1'; dependsOn = @('b') }); postBuild = @(@{ name = 'b'; script = 'b.ps1' }) } }
        }
        (Get-SetupDeploymentOrderIssue -WizardState $cross).Message -join ' ' | Should -Match 'different operation family'

        $hookDup = New-TestWizardState -Overrides @{
            AssetsAndHooks = [pscustomobject]@{ Assets = @(); Hooks = [ordered]@{ preImport = @(@{ name = 'dup'; script = 'h.ps1' }, @{ name = 'dup'; script = 'h.ps1' }) } }
        }
        (Get-SetupDeploymentOrderIssue -WizardState $hookDup).Message -join ' ' | Should -Match 'more than once'

        $badHookDeps = New-TestWizardState -Overrides @{
            AssetsAndHooks = [pscustomobject]@{ Assets = @(); Hooks = [ordered]@{ preImport = @(@{ name = 'h'; script = 'h.ps1'; dependsOn = @('') }) } }
        }
        (Get-SetupDeploymentOrderIssue -WizardState $badHookDeps).Message -join ' ' | Should -Match 'dependsOn entries must not be empty'
        $badHookShape = New-TestWizardState -Overrides @{
            AssetsAndHooks = [pscustomobject]@{ Assets = @(); Hooks = [ordered]@{ preImport = @(@{ name = 'h'; script = 'h.ps1'; dependsOn = 5 }) } }
        }
        (Get-SetupDeploymentOrderIssue -WizardState $badHookShape).Message -join ' ' | Should -Match 'dependsOn must be a string or an array'
        (Set-SetupDeploymentOrderTargetDependencies -WorkingState (Copy-SetupDeploymentOrderWizardState -WizardState (New-TestWizardState)) -Target ([pscustomobject]@{ Section = 'Missing' }) -DependsOn @()) | Should -BeFalse
    }

    It 'writes item dependsOn values directly into each edited section' {
        $state = New-TestWizardState -Overrides @{
            DataEntries = @('items')
            Modules = [pscustomobject]@{ Modules = @(@{ type = 'bicep'; path = 'infrastructure/main.bicep' }); ShapeError = '' }
            SharePointPnp = [pscustomobject]@{ SiteUrlEnvironmentVariable = 'SHAREPOINT_SITE_URL'; Sets = @([ordered]@{ name = 'core'; path = 'sharepoint/core'; siteUrlEnvironmentVariable = ''; export = $true }) }
            ClassicPowerPagesSites = @(@{ name = 'Portal'; path = 'pages/portal' })
            SolutionData = [pscustomobject]@{ Solutions = @(@{ name = 'ContosoApp'; codeSites = @('sites/portal') }) }
            CmrApps = @('33333333-3333-3333-3333-333333333333')
            ConfigurationSettings = [ordered]@{}
        }
        $working = Copy-SetupDeploymentOrderWizardState -WizardState $state
        $targets = @(Get-SetupDeploymentOrderTargetFromWizardState -WizardState $working)
        $edit = {
            param([string]$id, [string[]]$deps)
            $target = $targets | Where-Object Id -eq $id | Select-Object -First 1
            (Set-SetupDeploymentOrderTargetDependencies -WorkingState $working -Target $target -DependsOn $deps) | Should -BeTrue
        }
        & $edit 'data:items' @('phase:postImport')
        & $edit 'module:infrastructure/main.bicep' @('data:items')
        & $edit 'sharepoint:core' @('data:items')
        & $edit 'classicSite:Portal' @('phase:customizationsPublished')
        & $edit 'codeSite:sites/portal' @('phase:customizationsPublished')
        & $edit 'cmrApp:33333333-3333-3333-3333-333333333333' @('phase:sharePointDeployed')
        $working.DataEntries[0] | Should -BeOfType [System.Collections.IDictionary]
        $working.DataEntries[0]['tableName'] | Should -Be 'items'
        $working.DataEntries[0]['dependsOn'] | Should -Be @('phase:postImport')
        $working.Modules.Modules[0]['dependsOn'] | Should -Be @('data:items')
        $working.SharePointPnp.Sets[0]['dependsOn'] | Should -Be @('data:items')
        $working.ClassicPowerPagesSites[0]['dependsOn'] | Should -Be @('phase:customizationsPublished')
        ($working.SolutionData.Solutions[0]['codeSites'][0])['path'] | Should -Be 'sites/portal'
        ($working.SolutionData.Solutions[0]['codeSites'][0])['dependsOn'] | Should -Be @('phase:customizationsPublished')
        $working.CmrApps[0]['key'] | Should -Be '33333333-3333-3333-3333-333333333333'
        $working.CmrApps[0]['dependsOn'] | Should -Be @('phase:sharePointDeployed')
        (Save-SetupDeploymentOrderWorkingState -WizardState $state -WorkingState $working) | Should -BeTrue
        $state.DataEntriesChanged | Should -BeTrue
        $state.ModulesChanged | Should -BeTrue
        $state.SharePointPnpChanged | Should -BeTrue
        $state.ClassicPowerPagesSitesChanged | Should -BeTrue
        $state.ConfigurationSettings['sharepointpnp']['sets'][0]['dependsOn'] | Should -Be @('data:items')
        $state.ConfigurationSettings['cmrApps'][0]['key'] | Should -Be '33333333-3333-3333-3333-333333333333'

        # Clearing dependencies removes dependsOn and preserves string shorthand.
        $working2 = Copy-SetupDeploymentOrderWizardState -WizardState $state
        $target2 = @(Get-SetupDeploymentOrderTargetFromWizardState -WizardState $working2) | Where-Object Id -eq 'module:infrastructure/main.bicep' | Select-Object -First 1
        [void](Set-SetupDeploymentOrderTargetDependencies -WorkingState $working2 -Target $target2 -DependsOn @())
        $working2.Modules.Modules[0].Contains('dependsOn') | Should -BeFalse
        $cmrBad = [pscustomobject]@{ Section = 'CmrApp'; Index = 5; Id = 'cmrApp:x'; SolutionIndex = -1; CodeSiteIndex = -1 }
        (Set-SetupDeploymentOrderTargetDependencies -WorkingState $working2 -Target $cmrBad -DependsOn @('phase:postImport')) | Should -BeFalse
    }

    It 'commits CMR dependencies through the managed CMR configuration and settings' {
        $cmrState = [pscustomobject]@{
            RequiresDataverse = $true
            CmrCliVersion     = '1.2.0'
            CmrNodeVersion    = '24.11.1'
            Apps              = @([ordered]@{ key = 'contacts' })
        }
        $state = New-TestWizardState -Overrides @{
            Cmr = $cmrState
            ConfigurationSettings = [ordered]@{ requiresDataverse = $true; cmrApps = @([ordered]@{ key = 'contacts' }) }
        }
        $working = Copy-SetupDeploymentOrderWizardState -WizardState $state
        $target = @(Get-SetupDeploymentOrderTargetFromWizardState -WizardState $working) | Where-Object Id -eq 'cmrApp:contacts' | Select-Object -First 1

        (Set-SetupDeploymentOrderTargetDependencies -WorkingState $working -Target $target -DependsOn @('phase:sharePointDeployed')) | Should -BeTrue
        (Save-SetupDeploymentOrderWorkingState -WizardState $state -WorkingState $working) | Should -BeTrue

        $state.CmrChanged | Should -BeTrue
        $state.Cmr.Apps[0]['key'] | Should -Be 'contacts'
        $state.Cmr.Apps[0]['dependsOn'] | Should -Be @('phase:sharePointDeployed')
        $state.ConfigurationSettings['cmrApps'][0]['dependsOn'] | Should -Be @('phase:sharePointDeployed')
    }

    It 'edits item dependencies and named hook steps through the setup menu' {
        $state = New-TestWizardState -Overrides @{
            RepositoryRoot = $script:tempRepo
            DataEntries = @(@{ name = 'items'; path = 'data/items' })
            Modules = [pscustomobject]@{ Modules = @(@{ type = 'bicep'; path = 'infrastructure/main.bicep' }); ShapeError = '' }
            SharePointPnp = [pscustomobject]@{ SiteUrlEnvironmentVariable = 'SHAREPOINT_SITE_URL'; Sets = @() }
            ClassicPowerPagesSites = @()
            SolutionData = [pscustomobject]@{ Solutions = @(@{ name = 'ContosoApp' }) }
            CmrApps = @()
            AssetsAndHooks = [pscustomobject]@{
                Assets = @('hooks')
                Hooks  = [ordered]@{ preImport = @('hooks/other.ps1', @{ name = 'seed'; script = 'hooks/seed.ps1'; dependsOn = @() }) }
            }
        }
        $script:menuMode = 'target'
        $script:inputName = 'seed'
        $script:stageIndex = [Array]::IndexOf(@(Get-SetupDeploymentHookStageName), 'postDeploy')
        Mock Read-TextWithDefault {
            switch -Wildcard ($Prompt) {
                '*Depends on for*' { return 'phase:postImport' }
                '*Steps that must run first*' { return 'data:items' }
                '*script path*' { return 'hooks/seed.ps1' }
                '*name' { return $script:inputName }
                default { return $null }
            }
        }
        Mock Read-YesNo { return $true }
        Mock Select-FromMenu {
            $itemList = @($Items)
            switch -Wildcard ($Title) {
                'Configure deployment order*' {
                    if ($script:menuMode -eq 'target') {
                        $script:menuMode = 'edit-hook'
                        return [Array]::IndexOf($itemList, ($itemList | Where-Object { $_ -like 'Configuration data: items*' } | Select-Object -First 1))
                    }
                    if ($script:menuMode -eq 'edit-hook') {
                        $script:menuMode = 'done'
                        return [Array]::IndexOf($itemList, ($itemList | Where-Object { $_ -like 'Hook step: seed*' } | Select-Object -First 1))
                    }
                    return [Array]::IndexOf($itemList, 'Done')
                }
                'Which hook stage*' { return $script:stageIndex }
                default { return 0 }
            }
        }
        $result = Invoke-SetupDeploymentOrderEditor -WizardState $state -RepositoryRoot $script:tempRepo -DataPath @('data/items') -HelpDocRelativePath 'docs/setup/deployment-ordering.md' -HelpRef 'stable'
        $result.Changed | Should -BeTrue
        $result.AssetsAndHooksChanged | Should -BeTrue
        $state.DataEntries[0]['dependsOn'] | Should -Be @('phase:postImport')
        $state.DataEntriesChanged | Should -BeTrue
        $seed = @(Get-SetupDeploymentOrderNamedHookEntry -AssetsAndHooks $result.AssetsAndHooks | Where-Object Name -eq 'seed')
        $seed[0].DependsOn | Should -Be @('data:items')
        $seed[0].Stage | Should -Be 'postDeploy'
    }

    It 'renders plan rows for names without hook names' {
        $plan = @(Get-SetupDeploymentOrderPlan -Targets @() -AssetsAndHooks ([pscustomobject]@{ Assets = @(); Hooks = [ordered]@{ postDeploy = @(@{ name = ''; script = 'x.ps1' }) } }) -Solutions @())
        @($plan | Where-Object Step -eq 'Hook step: (unnamed step)').Count | Should -Be 1
    }

    It 'matches runtime data chains and dependency-ordered hooks in the setup plan' {
        $state = New-TestWizardState -Overrides @{
            DataEntries = @(
                @{ name = 'first'; tableName = 'contoso_first'; path = 'data/first'; dependsOn = @('phase:postDeploy') }
                @{ name = 'second'; tableName = 'contoso_second'; path = 'data/second' }
            )
            AssetsAndHooks = [pscustomobject]@{
                Assets = @()
                Hooks  = [ordered]@{
                    postDeploy = @(
                        @{ name = 'later'; script = 'hooks/later.ps1'; dependsOn = @('first-hook') }
                        @{ name = 'first-hook'; script = 'hooks/first.ps1'; dependsOn = @() }
                        @{ path = 'hooks/legacy.ps1' }
                    )
                }
            }
        }
        $targets = @(Get-SetupDeploymentOrderTargetFromWizardState -WizardState $state)
        ($targets | Where-Object Id -eq 'data:second').HasExplicitDependencies | Should -BeFalse
        $resolved = Get-SetupDeploymentOrderResolvedPlan -Targets $targets -AssetsAndHooks $state.AssetsAndHooks -Solutions @()
        @($resolved.Issues).Count | Should -Be 0
        @($resolved.ItemsByPhase['postDeploy'] | ForEach-Object Id) | Should -Be @('data:first', 'data:second')
        $plan = @(Get-SetupDeploymentOrderPlan -Targets $targets -AssetsAndHooks $state.AssetsAndHooks -Solutions @())
        @($plan | Where-Object Type -eq 'Hook step' | ForEach-Object Step) | Should -Be @('Hook step: first-hook', 'Hook step: later')
        $legacy = @(Get-SetupDeploymentOrderNamedHookEntry -AssetsAndHooks $state.AssetsAndHooks | Where-Object Name -eq '')
        $legacy.Count | Should -Be 0
    }

    It 'writes explicit empty dependsOn for none and removes dependsOn for default' {
        $state = New-TestWizardState -Overrides @{
            DataEntries = @(@{ tableName = 'items'; path = 'data/items' })
            ConfigurationSettings = [ordered]@{}
        }
        $working = Copy-SetupDeploymentOrderWizardState -WizardState $state
        $target = @(Get-SetupDeploymentOrderTargetFromWizardState -WizardState $working) | Where-Object Id -eq 'data:items' | Select-Object -First 1
        (Set-SetupDeploymentOrderTargetDependencies -WorkingState $working -Target $target -DependsOn @() -ExplicitEmpty) | Should -BeTrue
        $working.DataEntries[0].Contains('dependsOn') | Should -BeTrue
        @($working.DataEntries[0]['dependsOn']).Count | Should -Be 0
        (Get-SetupDeploymentOrderSummary -WizardState $working) | Should -Match '1 item dependency override'

        $working2 = Copy-SetupDeploymentOrderWizardState -WizardState $working
        $target2 = @(Get-SetupDeploymentOrderTargetFromWizardState -WizardState $working2) | Where-Object Id -eq 'data:items' | Select-Object -First 1
        (Set-SetupDeploymentOrderTargetDependencies -WorkingState $working2 -Target $target2 -DependsOn @()) | Should -BeTrue
        $working2.DataEntries[0].Contains('dependsOn') | Should -BeFalse
        (Get-SetupDeploymentOrderSummary -WizardState $working2) | Should -Be 'Default deployment order'

        $stringState = New-TestWizardState -Overrides @{ DataEntries = @('plain'); ConfigurationSettings = [ordered]@{} }
        $stringWorking = Copy-SetupDeploymentOrderWizardState -WizardState $stringState
        $stringTarget = @(Get-SetupDeploymentOrderTargetFromWizardState -WizardState $stringWorking) | Where-Object Id -eq 'data:plain' | Select-Object -First 1
        (Set-SetupDeploymentOrderTargetDependencies -WorkingState $stringWorking -Target $stringTarget -DependsOn @() -ExplicitEmpty) | Should -BeTrue
        $stringWorking.DataEntries[0]['tableName'] | Should -Be 'plain'
        $stringWorking.DataEntries[0].Contains('dependsOn') | Should -BeTrue
    }

    It 'preserves explicit empty named hook dependencies when edited or created' {
        $script:hookAnswerQueue = [System.Collections.Generic.Queue[string]]::new()
        Mock Select-FromMenu { 0 }
        Mock Read-TextWithDefault {
            param($Prompt, $DefaultValue, [switch]$AllowEmpty)
            $null = @($Prompt, $AllowEmpty)
            if ($script:hookAnswerQueue.Count -gt 0) { return $script:hookAnswerQueue.Dequeue() }
            return $DefaultValue
        }

        $explicitEmpty = [ordered]@{ name = 'seed'; script = 'hooks/seed.ps1'; dependsOn = @() }
        $preserved = Read-SetupDeploymentOrderNamedHookStep -ExistingEntry $explicitEmpty -CurrentStage 'preDeploy' -RepositoryRoot $script:tempRepo -OtherStepNames @('other') -HelpDocRelativePath 'docs/setup/deployment-ordering.md' -HelpRef 'test'
        $preserved.Stage | Should -Be 'preDeploy'
        $preserved.Entry.Contains('dependsOn') | Should -BeTrue
        @($preserved.Entry['dependsOn']).Count | Should -Be 0

        $plain = [ordered]@{ name = 'seed'; script = 'hooks/seed.ps1' }
        $defaulted = Read-SetupDeploymentOrderNamedHookStep -ExistingEntry $plain -CurrentStage 'preDeploy' -RepositoryRoot $script:tempRepo -OtherStepNames @('other') -HelpDocRelativePath 'docs/setup/deployment-ordering.md' -HelpRef 'test'
        $defaulted.Entry.Contains('dependsOn') | Should -BeFalse

        $script:hookAnswerQueue.Enqueue('added')
        $script:hookAnswerQueue.Enqueue('hooks/seed.ps1')
        $script:hookAnswerQueue.Enqueue('none')
        $created = Read-SetupDeploymentOrderNamedHookStep -InitialTarget ([pscustomobject]@{ Stage = 'postDeploy' }) -RepositoryRoot $script:tempRepo -HelpDocRelativePath 'docs/setup/deployment-ordering.md' -HelpRef 'test'
        $created.Stage | Should -Be 'postDeploy'
        $created.Entry.Contains('dependsOn') | Should -BeTrue
        @($created.Entry['dependsOn']).Count | Should -Be 0

        $script:hookAnswerQueue.Enqueue('seed')
        $script:hookAnswerQueue.Enqueue('hooks/seed.ps1')
        $script:hookAnswerQueue.Enqueue('default')
        $withDependencies = [ordered]@{ name = 'seed'; script = 'hooks/seed.ps1'; dependsOn = @('phase:preImport') }
        $reset = Read-SetupDeploymentOrderNamedHookStep -ExistingEntry $withDependencies -CurrentStage 'preDeploy' -RepositoryRoot $script:tempRepo -OtherStepNames @('other') -HelpDocRelativePath 'docs/setup/deployment-ordering.md' -HelpRef 'test'
        $reset.Entry.Contains('dependsOn') | Should -BeFalse
    }

    It 'restores default item dependencies with the default token in the editor' {
        $state = New-TestWizardState -Overrides @{
            RepositoryRoot = $script:tempRepo
            DataEntries = @(@{ name = 'items'; path = 'data/items'; dependsOn = @('phase:postImport') })
        }
        $script:orderMenuStep = 0
        Mock Select-FromMenu {
            param($Title, $Items)
            $items = @($Items)
            if ($Title -like 'Configure deployment order*') {
                if ($script:orderMenuStep -eq 0) {
                    $script:orderMenuStep = 1
                    return [Array]::IndexOf($items, ($items | Where-Object { $_ -like 'Configuration data: items*' } | Select-Object -First 1))
                }
                return [Array]::IndexOf($items, 'Done')
            }
            return 0
        }
        Mock Read-TextWithDefault { 'default' }
        $result = Invoke-SetupDeploymentOrderEditor -WizardState $state -RepositoryRoot $script:tempRepo -DataPath @('data/items') -HelpDocRelativePath 'docs/setup/deployment-ordering.md' -HelpRef 'test'
        $result.Changed | Should -BeTrue
        $state.DataEntries[0].Contains('dependsOn') | Should -BeFalse
    }

    It 'does not fabricate asset paths when wizard hooks lack an Assets property' {
        $state = New-TestWizardState -Overrides @{
            AssetsAndHooks = [pscustomobject]@{ Hooks = [ordered]@{} }
        }
        $issues = @(Get-SetupDeploymentOrderIssue -WizardState $state -RepositoryRoot $script:tempRepo -Assets @($null) -AssetsAndHooks $state.AssetsAndHooks)
        @($issues | Where-Object { $_.Message -match 'path is empty' }).Count | Should -Be 0
        @($issues).Count | Should -Be 0
        $nullAssets = New-TestWizardState -Overrides @{
            AssetsAndHooks = [pscustomobject]@{ Assets = $null; Hooks = [ordered]@{} }
        }
        @(Get-SetupDeploymentOrderIssue -WizardState $nullAssets -RepositoryRoot $script:tempRepo -AssetsAndHooks $nullAssets.AssetsAndHooks).Count | Should -Be 0
    }

    It 'validates hook wildcard and per-solution hook dependencies in setup' {
        $valid = New-TestWizardState -Overrides @{
            AssetsAndHooks = [pscustomobject]@{
                Assets = @()
                Hooks  = [ordered]@{
                    postDeploy = @(
                        'hooks/legacy.ps1'
                        @{ name = 'all'; script = 'hooks/all.ps1'; dependsOn = @('hook:*') }
                    )
                }
            }
        }
        @(Get-SetupDeploymentOrderIssue -WizardState $valid).Count | Should -Be 0
        @((Get-SetupDeploymentOrderPlan -Targets @() -AssetsAndHooks $valid.AssetsAndHooks -Solutions @()) | Where-Object Type -eq 'Hook step' | ForEach-Object Step) |
            Should -Be @('Hook step: all')

        $cyclic = New-TestWizardState -Overrides @{
            AssetsAndHooks = [pscustomobject]@{
                Assets = @()
                Hooks  = [ordered]@{
                    postDeploy = @(
                        @{ name = 'all'; script = 'hooks/all.ps1'; dependsOn = @('hook:*') }
                        'hooks/legacy.ps1'
                    )
                }
            }
        }
        (Get-SetupDeploymentOrderIssue -WizardState $cyclic).Message -join ' ' | Should -Match 'unresolved dependencies'

        $perSolution = New-TestWizardState -Overrides @{
            SolutionData = [pscustomobject]@{ Solutions = @(@{ name = 'Core' }) }
            AssetsAndHooks = [pscustomobject]@{
                Assets = @()
                Hooks  = [ordered]@{
                    postSolutionImport = @(@{ name = 'h'; script = 'hooks/h.ps1'; dependsOn = @('phase:postImport') })
                }
            }
        }
        (Get-SetupDeploymentOrderIssue -WizardState $perSolution).Message -join ' ' | Should -Match 'per-solution hooks run before'
    }
}
