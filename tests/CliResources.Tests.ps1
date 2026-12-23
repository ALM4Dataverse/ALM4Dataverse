[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Test fixtures create isolated temporary files under Pester TestDrive.')]
param()

BeforeAll {
    $script:repoRoot = Split-Path $PSScriptRoot -Parent
    Import-Module (Join-Path $script:repoRoot 'cli/Alm4Dataverse.Cli.psd1') -Force

    function New-RichCliRepository {
        $path = Join-Path $TestDrive ("rich-" + [guid]::NewGuid().ToString('n'))
        $null = New-Item -ItemType Directory -Path $path -Force
        $config = @'
@{
    provider = 'GitHub'
    repository = 'acme/shared'
    ref = 'main'
    branches = @{
        main = @{
            developmentEnvironment = 'Dev-main'
            deploymentEnvironments = @('TEST', 'PROD')
            scheduledAnalysisEnvironments = @('TEST')
            buildValidation = @{ environmentName = ''; baselineRelease = '' }
        }
    }
    solutions = @(
        @{ name = 'Core'; deployUnmanaged = $false; mappings = @(@{ type = 'Folder'; source = 'web'; destination = 'WebResources' }); solutionCheck = @{ enabled = $true } }
        @{ name = 'Base' }
    )
    d365Apps = @(@{ uniqueName = 'CustomerService'; minimumVersion = '9.2.0' })
    classicPowerPagesSites = @(@{ name = 'portal'; path = 'sites/portal'; websiteId = 'abc' })
    data = @(@{ tableName = 'contoso_product'; name = 'products'; path = 'data/products' })
    dataJobs = @{ maxParallel = 2 }
    assets = @('custom-hooks')
    hooks = @{ postExport = 'hooks/post.ps1'; preBuild = @('a.ps1', 'b.ps1') }
    sharepointpnp = @{ siteUrlEnvironmentVariable = 'SPO_URL'; sets = @(@{ name = 'core'; path = 'sharepoint/core' }) }
    modules = @(@{ type = 'bicep'; path = 'infra/main.bicep'; scope = @{ type = 'resourceGroup' } })
    organizationSettings = @{ AutoSave = $true }
    runner = @{ GitHub = @{ default = @{ runsOn = @('ubuntu-latest') }; jobs = @{} } }
    buildVersion = @{ default = '1.0.0'; branches = @{ main = '2.0.0' } }
    export = @{ parallel = $true; maxParallel = 2 }
    build = @{ parallel = $false; maxParallel = 1; versionCollisionGuard = $true }
    workarounds = @{ agentFileAttachmentPaths = $true }
    usePackageDeployer = $false
    importTimeoutSeconds = 3600
    buildValidation = @{ baselineRelease = '@TEST' }
    solutionCheck = @{ enabled = $true; failThreshold = 'High'; geo = 'UnitedStates' }
    pacCliVersion = '2.0.0'
    nodeVersion = '22'
    scriptDependencies = @{ 'PnP.PowerShell' = '3.0.0' }
    cloud = 'public'
    GitHubDeploymentPromotionMode = 'environment-approval'
}
'@
        [System.IO.File]::WriteAllText((Join-Path $path 'alm-config.psd1'), $config)
        return $path
    }

    function Invoke-RichCli {
        param([string[]]$Arguments, [string]$StateDir = $script:State, [string]$TargetPath = '', [switch]$NoTarget)
        $cliArgs = @($Arguments)
        if (-not $NoTarget -and $TargetPath) { $cliArgs += @('--local', $TargetPath) }
        $cliArgs += @('--output', 'json')
        $result = Invoke-Alm4dCli -Arguments $cliArgs -StateDir $StateDir
        return [pscustomobject]@{ ExitCode = $result.ExitCode; Output = $result.Output; Envelope = $result.Envelope; Data = $result.Envelope.data }
    }
}

Describe 'alm4d read commands' {
    BeforeEach {
        $script:State = Join-Path $TestDrive ("state-" + [guid]::NewGuid().ToString('n'))
        $script:Repo = New-RichCliRepository
    }

    It 'describes the target, config and all configured resource collections' {
        foreach ($cliArgs in @(
                @('target', 'show'), @('repo', 'show'), @('provider', 'show'), @('shared', 'show'), @('publication', 'show'), @('cloud', 'show'),
                @('config', 'show'), @('config', 'show', '--effective'), @('config', 'validate'), @('config', 'diff'),
                @('config', 'explain', 'branches'), @('config', 'ownership'), @('config', 'ownership', 'branches'),
                @('branch', 'list'), @('branch', 'show', 'main'), @('environment', 'list'), @('environment', 'show', 'TEST'),
                @('solution', 'list'), @('solution', 'show', 'Core'), @('solution', 'mapping', 'list', 'Core'), @('solution', 'mapping', 'show', 'Core', 'web'),
                @('solution-check', 'show'), @('d365-app', 'list'), @('d365-app', 'show', 'CustomerService'),
                @('classic-pages', 'list'), @('classic-pages', 'show', 'portal'), @('data', 'list'), @('data', 'show', 'products'),
                @('asset', 'list'), @('asset', 'show', 'custom-hooks'), @('hook', 'list'), @('hook', 'show', 'postExport'),
                @('sharepoint', 'list'), @('sharepoint', 'show', 'core'), @('infrastructure-module', 'list'), @('infrastructure-module', 'show', 'infra/main.bicep'),
                @('runner', 'show'), @('tuning', 'show'), @('workaround', 'show'), @('deployment', 'show'), @('runtime', 'list'), @('runtime', 'show')
            )) {
            $result = Invoke-RichCli -Arguments $cliArgs -TargetPath $script:Repo
            $result.ExitCode | Should -Be 0 -Because ($cliArgs -join ' ')
            $result.Envelope.status | Should -Not -Be 'failed' -Because ($cliArgs -join ' ')
        }
        $validate = Invoke-RichCli -Arguments @('config', 'validate') -TargetPath $script:Repo
        $validate.Data.valid | Should -BeTrue
        $explain = Invoke-RichCli -Arguments @('config', 'explain', 'branches') -TargetPath $script:Repo
        $explain.Data.ownership | Should -Not -BeNullOrEmpty
    }

    It 'reports missing configured resources with not-found errors' {
        foreach ($cliArgs in @(
                @('branch', 'show', 'missing'), @('environment', 'show', 'missing'), @('solution', 'show', 'missing'),
                @('solution', 'mapping', 'list', 'missing'), @('d365-app', 'show', 'missing'), @('classic-pages', 'show', 'missing'),
                @('data', 'show', 'missing'), @('asset', 'show', 'missing'), @('hook', 'show', 'missing'),
                @('sharepoint', 'show', 'missing'), @('infrastructure-module', 'show', 'missing')
            )) {
            $result = Invoke-RichCli -Arguments $cliArgs -TargetPath $script:Repo
            $result.ExitCode | Should -Be 4 -Because ($cliArgs -join ' ')
        }
    }
}

Describe 'alm4d configuration mutations' {
    BeforeEach {
        $script:State = Join-Path $TestDrive ("state-" + [guid]::NewGuid().ToString('n'))
        $script:Repo = New-RichCliRepository
    }

    It 'stages and applies updates across the managed resource groups' {
        $changeSetName = 'resources'
        $first = Invoke-RichCli -Arguments @('cloud', 'set', 'test', '--change-set', $changeSetName) -TargetPath $script:Repo
        $first.ExitCode | Should -Be 0 -Because $(if ($first.Envelope.errors) { $first.Envelope.errors[0].message } else { 'no error' })
        foreach ($command in @(
                @('shared', 'source', 'set', '--source-github', 'acme/newshared', '--source-ref', 'stable'),
                @('branch', 'add', 'develop', '--dev', 'Dev-develop', '--environment', 'UAT', '--scheduled-analysis', 'UAT', '--build-validation', 'on', '--build-environment', 'Build-develop', '--baseline', '@UAT'),
                @('branch', 'set', 'develop', '--dev', 'Dev-develop2', '--environment', 'UAT', '--build-validation', 'off'),
                @('environment', 'set', 'UAT', '--branch', 'develop', '--compare-schedule', 'on'),
                @('solution', 'add', 'NewSolution', '--unmanaged', 'on', '--check', 'on', '--code-app', 'apps/a', '--code-site', 'sites/s'),
                @('solution', 'set', 'NewSolution', '--service-account-key', 'SVC', '--publish-method', 'pac'),
                @('solution', 'mapping', 'add', 'NewSolution', '--type', 'FileToFile', '--source', 'plugins/x.dll', '--destination', 'x.dll', '--build-executable', 'dotnet', '--build-name', 'Build X', '--build-arguments', 'build', '--build-arguments', 'x.csproj', '--build-working-directory', '.', '--build-parallel', 'on'),
                @('solution', 'mapping', 'set', 'NewSolution', '--source', 'plugins/x.dll', '--destination', 'y.dll', '--build-executable', 'msbuild'),
                @('solution', 'mapping', 'remove', 'NewSolution', '--source', 'plugins/x.dll'),
                @('solution', 'move', 'NewSolution', '--index', '1'),
                @('solution', 'remove', 'NewSolution'),
                @('solution', 'move', 'Base', '--before', 'Core'),
                @('solution-check', 'set', '--enabled', 'off', '--geo', 'Europe', '--fail-threshold', 'Medium', '--rule-set', 'none', '--max-parallel', '1', '--excluded-file', '*.png'),
                @('d365-app', 'set', 'CustomerService', '--minimum-version', '9.3.0'),
                @('d365-app', 'add', 'Sales', '--minimum-version', '9.2.0'), @('d365-app', 'remove', 'Sales'),
                @('classic-pages', 'set', 'portal', '--website-id', 'def'),
                @('classic-pages', 'add', 'second', '--path', 'sites/second'), @('classic-pages', 'remove', 'second'),
                @('data', 'set', 'products', '--path', 'data/products2', '--upsert', 'on', '--columns', 'name,code'),
                @('data', 'add', 'other', '--table', 'contoso_other', '--path', 'data/other'), @('data', 'remove', 'other'),
                @('asset', 'add', 'newasset'), @('asset', 'remove', 'newasset'),
                @('hook', 'set', 'preDeploy', '--path', 'hooks/pre.ps1'), @('hook', 'remove', 'preDeploy'),
                @('sharepoint', 'set', 'core', '--path', 'sharepoint/core2', '--export', 'off'),
                @('sharepoint', 'add', 'second', '--path', 'sharepoint/second'), @('sharepoint', 'remove', 'second'),
                @('infrastructure-module', 'set', 'infra/main.bicep', '--type', 'terraform'),
                @('infrastructure-module', 'add', 'infra/other.tf', '--type', 'terraform'), @('infrastructure-module', 'remove', 'infra/other.tf'),
                @('setting', 'set', 'NewSetting', '--phase', 'post-deploy-organization', '--value', '@(1, 2)'),
                @('setting', 'unset', 'NewSetting', '--phase', 'post-deploy-organization'),
                @('runner', 'set', '--provider', 'azDO', '--scope', 'build', '--vm-image', 'ubuntu-latest', '--demands', 'Agent.OS -equals Linux', '--container-image', 'img:latest'),
                @('tuning', 'set', '--version-default', '1.1.0', '--branch-version', 'main=2.1.0', '--export-parallel', 'off', '--build-parallel', 'on', '--build-max-parallel', '2', '--version-collision-guard', 'off', '--use-package-deployer', 'on', '--baseline', '@PROD'),
                @('workaround', 'set', '--agent-file-attachment-paths', 'off'),
                @('runtime', 'set', '--kind', 'script', '--name', 'X', '--version', '1.0.0'), @('runtime', 'remove', '--kind', 'script', '--name', 'X'),
                @('runtime', 'remove', '--kind', 'pac'), @('runtime', 'set', '--kind', 'node', '--version', '22'),
                @('runtime', 'set', '--kind', 'nuget', '--name', 'DotLiquid', '--version', '2.3.260'),
                @('deployment', 'set', '--promotion', 'manual-gate-tag', '--use-environments', 'off', '--use-repository-variable-prefix', 'on', '--immutable-subject', 'off', '--use-extension', 'off'),
                @('publication', 'set', '--mode', 'pull-request'),
                @('branch', 'remove', 'develop')
            )) {
            $result = Invoke-RichCli -Arguments ($command + @('--change-set', $changeSetName)) -TargetPath $script:Repo
            $result.ExitCode | Should -Be 0 -Because ($command -join ' ')
            $result.Envelope.status | Should -Not -Be 'failed' -Because ($command -join ' ')
        }
        $plan = Invoke-RichCli -Arguments @('change-set', 'plan', $changeSetName) -TargetPath $script:Repo
        $plan.ExitCode | Should -Be 0 -Because $(if ($plan.Envelope.errors) { $plan.Envelope.errors[0].message } else { 'no error' })
        $plan.Data.status | Should -Be 'ready'
        $apply = Invoke-RichCli -Arguments @('apply', $plan.Data.planId, '--yes') -NoTarget
        $apply.ExitCode | Should -Be 0
        $config = Import-PowerShellDataFile -LiteralPath (Join-Path $script:Repo 'alm-config.psd1')
        $config.cloud | Should -Be 'test'
        $config.repository | Should -Be 'acme/newshared'
        $config.ref | Should -Be 'stable'
        $config.branches.ContainsKey('develop') | Should -BeFalse
        $config.solutions[0].name | Should -Be 'Base'
        $config.d365Apps[0].minimumVersion | Should -Be '9.3.0'
        $config.classicPowerPagesSites[0].websiteId | Should -Be 'def'
        $config.modules[0].type | Should -Be 'terraform'
        $config.runner.azDO.jobs.build.container.image | Should -Be 'img:latest'
        $config.buildVersion.branches.main | Should -Be '2.1.0'
        $config.workarounds.agentFileAttachmentPaths | Should -BeFalse
        $config.importTimeoutSeconds | Should -Be 3600
        $config.usePackageDeployer | Should -BeTrue
        $config.GitHubUseEnvironments | Should -BeFalse
        $config.scriptDependencies.Keys | Should -Contain 'PnP.PowerShell'
    }

    It 'creates provider action plans for environments, identities and values' {
        $commands = @(
            @('environment', 'add', 'STAGE', '--branch', 'main', '--order', '2', '--dataverse', 'https://example.crm.dynamics.com'),
            @('environment', 'remove', 'PROD', '--branch', 'main'),
            @('identity', 'add', 'deploy-test', '--auth', 'workload-identity', '--app-id', '00000000-0000-0000-0000-000000000001', '--tenant', '00000000-0000-0000-0000-000000000002'),
            @('identity', 'set', 'deploy-test', '--auth', 'client-secret'),
            @('identity', 'bind', 'deploy-test', '--environment', 'TEST', '--service-account', 'svc@example.com'),
            @('identity', 'secret', 'rotate', 'deploy-test'),
            @('identity', 'remove', 'deploy-test'),
            @('value', 'set', 'DATAVERSE_URL', '--environment', 'TEST', '--value', 'https://example.crm.dynamics.com'),
            @('value', 'unset', 'DATAVERSE_URL', '--environment', 'TEST')
        )
        $changeSetName = 'provider-actions'
        foreach ($command in $commands) {
            $result = Invoke-RichCli -Arguments ($command + @('--change-set', $changeSetName)) -TargetPath $script:Repo
            $result.ExitCode | Should -Be 0 -Because ($command -join ' ')
        }
        $plan = Invoke-RichCli -Arguments @('change-set', 'plan', $changeSetName) -TargetPath $script:Repo
        $plan.ExitCode | Should -Be 0
        $types = @($plan.Data.actions | ForEach-Object { $_.type })
        $types | Should -Contain 'provider.environment.ensure'
        $types | Should -Contain 'provider.environment.remove'
        $types | Should -Contain 'provider.identity.ensure'
        $types | Should -Contain 'provider.identity.bind'
        $types | Should -Contain 'provider.identity.secret.rotate'
        $types | Should -Contain 'provider.identity.remove'
        $types | Should -Contain 'provider.value.set'
        $types | Should -Contain 'provider.value.remove'
    }

    It 'rejects invalid resource operations at staging or plan time' {
        foreach ($command in @(
                @('hook', 'set', 'badStage', '--path', 'x.ps1'),
                @('solution', 'mapping', 'add', 'Core', '--type', 'Bad', '--source', 'a', '--destination', 'b'),
                @('data', 'add', 'bad')
            )) {
            $changeSetName = 'invalid-' + [guid]::NewGuid().ToString('n').Substring(0, 8)
            $result = Invoke-RichCli -Arguments ($command + @('--change-set', $changeSetName)) -TargetPath $script:Repo
            if ($result.ExitCode -eq 0) {
                $plan = Invoke-RichCli -Arguments @('change-set', 'plan', $changeSetName) -TargetPath $script:Repo
                $plan.ExitCode | Should -Not -Be 0 -Because ($command -join ' ')
            }
            else { $result.ExitCode | Should -Not -Be 0 }
        }
        $changeSetName = 'duplicate-solution'
        $null = Invoke-RichCli -Arguments @('solution', 'add', 'Temp', '--change-set', $changeSetName) -TargetPath $script:Repo
        $null = Invoke-RichCli -Arguments @('solution', 'add', 'Temp', '--change-set', $changeSetName) -TargetPath $script:Repo
        $plan = Invoke-RichCli -Arguments @('change-set', 'plan', $changeSetName) -TargetPath $script:Repo
        $plan.ExitCode | Should -Not -Be 0
        $plan.Envelope.errors[0].code | Should -Be 'solution_exists'
    }

    It 'converts a CMT schema into data entries and skips configured tables' {
        $schemaPath = Join-Path $TestDrive 'cli-cmt-schema.xml'
        Set-Content -LiteralPath $schemaPath -Value @'
<entities>
  <entityImportOrder>
    <entityName>contoso_widget</entityName>
    <entityName>contoso_product</entityName>
    <entityName>contoso_category</entityName>
  </entityImportOrder>
  <entity name="contoso_widget" disableplugins="true" skipupdate="true">
    <fields>
      <field name="contoso_widgetid" type="guid" />
      <field name="contoso_name" type="string" updateCompare="true" />
    </fields>
  </entity>
  <entity name="contoso_product">
    <fields><field name="contoso_productid" type="guid" /></fields>
  </entity>
  <entity name="contoso_category">
    <fields>
      <field name="contoso_categoryid" type="guid" updateCompare="true" />
      <field name="contoso_name" type="string" />
    </fields>
    <filter><condition attribute="statecode" operator="eq" value="0" /></filter>
  </entity>
</entities>
'@
        $before = Get-Content -LiteralPath (Join-Path $script:Repo 'alm-config.psd1') -Raw
        $changeSetName = 'cmt-conversion'
        $stage = Invoke-RichCli -Arguments @('data', 'convert-cmt', $schemaPath, '--change-set', $changeSetName) -TargetPath $script:Repo
        $stage.ExitCode | Should -Be 0
        (Get-Content -LiteralPath (Join-Path $script:Repo 'alm-config.psd1') -Raw) | Should -Be $before

        $plan = Invoke-RichCli -Arguments @('change-set', 'plan', $changeSetName) -TargetPath $script:Repo
        $plan.ExitCode | Should -Be 0 -Because $(if ($plan.Envelope.errors) { $plan.Envelope.errors[0].message } else { 'no error' })
        $plan.Data.status | Should -Be 'ready'
        $planWarnings = @($plan.Envelope.warnings) -join "`n"
        $planWarnings | Should -Match 'disableplugins'
        $planWarnings | Should -Match 'contoso_product'

        $apply = Invoke-RichCli -Arguments @('apply', $plan.Data.planId, '--yes') -NoTarget
        $apply.ExitCode | Should -Be 0
        $config = Import-PowerShellDataFile -LiteralPath (Join-Path $script:Repo 'alm-config.psd1')
        @($config.data | ForEach-Object { $_.tableName }) | Should -Be @('contoso_product', 'contoso_widget', 'contoso_category')
        $config.data[0].name | Should -Be 'products'
        $widget = @($config.data | Where-Object { $_.tableName -eq 'contoso_widget' })[0]
        $widget.columns | Should -Be @('contoso_widgetid', 'contoso_name')
        $widget.matchOn | Should -Be @('contoso_name')
        $widget.noUpdate | Should -BeTrue
        $widget.onDelete | Should -Be 'none'
        $category = @($config.data | Where-Object { $_.tableName -eq 'contoso_category' })[0]
        $category.fetchXml | Should -Match 'attribute name="contoso_name"'
        $categoryFetch = [xml]$category.fetchXml
        $categoryFetch.fetch.entity.filter.condition.attribute | Should -Be 'statecode'
        $category.onDelete | Should -Be 'none'

        $missing = Invoke-RichCli -Arguments @('data', 'convert-cmt', (Join-Path $TestDrive 'missing-cmt.xml')) -TargetPath $script:Repo
        $missing.ExitCode | Should -Be 2
        $missing.Envelope.errors[0].code | Should -Be 'file_not_found'
        $invalidPath = Join-Path $TestDrive 'invalid-cmt.xml'
        Set-Content -LiteralPath $invalidPath -Value '<schema />'
        $invalid = Invoke-RichCli -Arguments @('data', 'convert-cmt', $invalidPath) -TargetPath $script:Repo
        $invalid.ExitCode | Should -Be 2
        $invalid.Envelope.errors[0].code | Should -Be 'invalid_schema'
    }
}
