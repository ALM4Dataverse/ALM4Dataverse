BeforeAll {
    $root = Split-Path $PSScriptRoot -Parent
    . (Join-Path $root 'pipelines/scripts/common.ps1')
    $script:buildFile = Join-Path $root 'pipelines/scripts/build.ps1'
    $tokens = $null
    $errors = $null
    $script:buildAst = [System.Management.Automation.Language.Parser]::ParseFile($script:buildFile, [ref]$tokens, [ref]$errors)
    if ($errors.Count) { throw $errors[0] }
    foreach ($name in @('Copy-AlmBuildTree', 'Copy-AlmPlaywrightTestProject', 'Test-AlmBuildAssetCopyRequired', 'Copy-AlmBuildAsset', 'Invoke-AlmInfrastructureValidation')) {
        $definition = $script:buildAst.Find({
            param($node)
            $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq $name
        }, $true)
        Set-Item -Path "function:$name" -Value $definition.Body.GetScriptBlock()
    }
    function bicep {
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'Pester inspects this mock command signature.')]
        param([Parameter(ValueFromRemainingArguments)][string[]]$Arguments)
    }
    function terraform {
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'Pester inspects this mock command signature.')]
        param([Parameter(ValueFromRemainingArguments)][string[]]$Arguments)
    }
    function Compress-DataverseSolutionFile {
        [CmdletBinding()]
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'Pester inspects this mock command signature.')]
        param($Path, $OutputPath, $PackageType)
    }
}

Describe 'Infrastructure packaging' {
    BeforeEach {
        $script:root = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        $script:source = Join-Path $script:root 'source'
        $script:stage = Join-Path $script:root 'stage'
        New-Item -ItemType Directory -Path (Join-Path $script:source 'infra/app'), (Join-Path $script:source 'infra/shared'), $script:stage -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $script:source 'infra/main.bicep') -Value "module shared './shared.bicep' = {}"
        Set-Content -LiteralPath (Join-Path $script:source 'infra/shared.bicep') -Value '// sibling'
        Set-Content -LiteralPath (Join-Path $script:source 'infra/app/main.tf') -Value 'module "shared" { source = "../shared" }'
        Set-Content -LiteralPath (Join-Path $script:source 'infra/shared/main.tf') -Value '# shared'
        $script:modules = @(
            [pscustomobject]@{ Type = 'bicep'; Source = 'infra/main.bicep' }
            [pscustomobject]@{ Type = 'terraform'; Source = 'infra/app' }
        )
        $script:config = @{ modules = $script:modules; assets = @('infra/shared.bicep', 'infra/shared') }
        foreach ($module in $script:modules) {
            Copy-AlmBuildTree -SourceRoot $script:source -DestinationRoot $script:stage -RelativePath $module.Source -ExcludeInfrastructureSecrets:($module.Type -eq 'terraform')
        }
        $script:validationPath = $null
        $script:terraformCalls = @()
        Mock bicep {
            param([Parameter(ValueFromRemainingArguments)][string[]]$Arguments)
            Test-Path -LiteralPath (Join-Path (Split-Path -Parent $Arguments[1]) 'shared.bicep') | Should -BeTrue
            $global:LASTEXITCODE = 0
        }
        Mock terraform {
            param([Parameter(ValueFromRemainingArguments)][string[]]$Arguments)
            $script:validationPath = (Get-Location).Path
            $script:terraformCalls += ,@($Arguments)
            Test-Path -LiteralPath '../shared/main.tf' | Should -BeTrue
            if ($Arguments[0] -eq 'init') { New-Item -ItemType Directory -Path '.terraform' -Force | Out-Null }
            $global:LASTEXITCODE = 0
        }
    }

    It 'stages explicit sibling dependencies and validates from a separate tree' {
        Copy-AlmBuildAsset -Config $script:config -SourceRoot $script:source -DestinationRoot $script:stage
        Invoke-AlmInfrastructureValidation -Modules $script:modules -Config $script:config -ArtifactStagingDirectory $script:stage
        Should -Invoke bicep -Times 1 -Exactly
        $script:terraformCalls.Count | Should -Be 2
        $script:terraformCalls[0] | Should -Contain '-backend=false'
        $script:terraformCalls[1][0] | Should -Be 'validate'
        $script:validationPath | Should -Not -Be (Join-Path $script:stage 'infra/app')
        Test-Path -LiteralPath $script:validationPath | Should -BeFalse
        Test-Path -LiteralPath (Join-Path $script:stage 'infra/shared/main.tf') | Should -BeTrue
        Test-Path -LiteralPath (Join-Path $script:stage 'infra/app/.terraform') | Should -BeFalse
    }

    It 'merges duplicate and overlapping paths without nesting or losing files' {
        $script:config.assets = @('infra/shared', 'infra', 'infra/shared', 'infra/shared.bicep')
        Copy-AlmBuildAsset -Config $script:config -SourceRoot $script:source -DestinationRoot $script:stage
        Copy-AlmBuildAsset -Config $script:config -SourceRoot $script:source -DestinationRoot $script:stage
        Test-Path -LiteralPath (Join-Path $script:stage 'infra/shared/main.tf') | Should -BeTrue
        Test-Path -LiteralPath (Join-Path $script:stage 'infra/shared/shared') | Should -BeFalse
        Test-Path -LiteralPath (Join-Path $script:stage 'infra/app/main.tf') | Should -BeTrue
    }

    It 'packages the Playwright project without runner-local files' {
        $project = Join-Path $script:source 'tests/playwright'
        New-Item -ItemType Directory -Path (Join-Path $project 'tests'), (Join-Path $project 'node_modules/pkg'), (Join-Path $project '.auth'), (Join-Path $project 'playwright-report') -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $project 'package.json') -Value '{}'
        Set-Content -LiteralPath (Join-Path $project 'package-lock.json') -Value '{}'
        Set-Content -LiteralPath (Join-Path $project 'tests/example.spec.ts') -Value 'test'
        Set-Content -LiteralPath (Join-Path $project 'node_modules/pkg/index.js') -Value 'dependency'
        Set-Content -LiteralPath (Join-Path $project '.auth/user.json') -Value 'token'
        Set-Content -LiteralPath (Join-Path $project 'playwright-report/index.html') -Value 'report'
        foreach ($name in @('.env.local', '.npmrc', 'private-key.pem', 'cert.pfx', 'serviceaccount.json', 'tests/.env')) {
            Set-Content -LiteralPath (Join-Path $project $name) -Value 'secret'
        }

        Copy-AlmBuildAsset -Config @{ playwright = @{ enabled = $true; path = 'tests/playwright' } } -SourceRoot $script:source -DestinationRoot $script:stage

        Test-Path -LiteralPath (Join-Path $script:stage 'tests/playwright/package.json') | Should -BeTrue
        Test-Path -LiteralPath (Join-Path $script:stage 'tests/playwright/package-lock.json') | Should -BeTrue
        Test-Path -LiteralPath (Join-Path $script:stage 'tests/playwright/tests/example.spec.ts') | Should -BeTrue
        Test-Path -LiteralPath (Join-Path $script:stage 'tests/playwright/node_modules') | Should -BeFalse
        Test-Path -LiteralPath (Join-Path $script:stage 'tests/playwright/.auth') | Should -BeFalse
        Test-Path -LiteralPath (Join-Path $script:stage 'tests/playwright/playwright-report') | Should -BeFalse
        foreach ($name in @('.env.local', '.npmrc', 'private-key.pem', 'cert.pfx', 'serviceaccount.json', 'tests/.env')) {
            Test-Path -LiteralPath (Join-Path $script:stage "tests/playwright/$name") | Should -BeFalse
        }
    }

    It 'applies Playwright exclusions when an asset path overlaps the test project' {
        $project = Join-Path $script:source 'tests/playwright'
        New-Item -ItemType Directory -Path (Join-Path $project 'tests'), (Join-Path $project 'node_modules/pkg'), (Join-Path $project '.auth'), (Join-Path $script:source 'tests/other') -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $project 'package.json') -Value '{}'
        Set-Content -LiteralPath (Join-Path $project 'tests/example.spec.ts') -Value 'test'
        Set-Content -LiteralPath (Join-Path $project 'node_modules/pkg/index.js') -Value 'dependency'
        Set-Content -LiteralPath (Join-Path $project '.auth/user.json') -Value 'token'
        Set-Content -LiteralPath (Join-Path $project '.env.local') -Value 'secret'
        Set-Content -LiteralPath (Join-Path $project 'private-key.pem') -Value 'secret'
        Set-Content -LiteralPath (Join-Path $script:source 'tests/other/keep.txt') -Value 'keep'

        Copy-AlmBuildAsset -Config @{ assets = @('tests'); playwright = @{ enabled = $true; path = 'tests/playwright' } } -SourceRoot $script:source -DestinationRoot $script:stage

        Test-Path -LiteralPath (Join-Path $script:stage 'tests/other/keep.txt') | Should -BeTrue
        Test-Path -LiteralPath (Join-Path $script:stage 'tests/playwright/package.json') | Should -BeTrue
        Test-Path -LiteralPath (Join-Path $script:stage 'tests/playwright/tests/example.spec.ts') | Should -BeTrue
        Test-Path -LiteralPath (Join-Path $script:stage 'tests/playwright/node_modules') | Should -BeFalse
        Test-Path -LiteralPath (Join-Path $script:stage 'tests/playwright/.auth') | Should -BeFalse
        Test-Path -LiteralPath (Join-Path $script:stage 'tests/playwright/.env.local') | Should -BeFalse
        Test-Path -LiteralPath (Join-Path $script:stage 'tests/playwright/private-key.pem') | Should -BeFalse
    }

    It 'does not copy a descendant Playwright asset outside the guarded project copier' {
        $project = Join-Path $script:source 'tests/playwright'
        New-Item -ItemType Directory -Path (Join-Path $project 'tests'), (Join-Path $project 'node_modules/pkg') -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $project 'package.json') -Value '{}'
        Set-Content -LiteralPath (Join-Path $project 'tests/example.spec.ts') -Value 'test'
        Set-Content -LiteralPath (Join-Path $project 'node_modules/pkg/index.js') -Value 'dependency'

        Copy-AlmBuildAsset -Config @{ assets = @('tests/playwright/node_modules', 'tests/playwright/tests'); playwright = @{ enabled = $true; path = 'tests/playwright' } } -SourceRoot $script:source -DestinationRoot $script:stage

        Test-Path -LiteralPath (Join-Path $script:stage 'tests/playwright/package.json') | Should -BeTrue
        Test-Path -LiteralPath (Join-Path $script:stage 'tests/playwright/tests/example.spec.ts') | Should -BeTrue
        Test-Path -LiteralPath (Join-Path $script:stage 'tests/playwright/node_modules') | Should -BeFalse
    }

    It 'requires asset staging for explicit assets or an enabled Playwright project' {
        Test-AlmBuildAssetCopyRequired -Config @{} | Should -BeFalse
        Test-AlmBuildAssetCopyRequired -Config @{ assets = @() } | Should -BeFalse
        Test-AlmBuildAssetCopyRequired -Config @{ assets = @('assets') } | Should -BeTrue
        Test-AlmBuildAssetCopyRequired -Config @{ playwright = @{ enabled = $false } } | Should -BeFalse
        Test-AlmBuildAssetCopyRequired -Config @{ playwright = @{ enabled = $true; path = 'tests/playwright' } } | Should -BeTrue
        Test-AlmBuildAssetCopyRequired -Config @{ playwright = @{ enabled = $true; path = 'tests/playwright'; accounts = @('maker') } } | Should -BeTrue
        ([regex]::Matches($script:buildAst.Extent.Text, 'if \(Test-AlmBuildAssetCopyRequired -Config \$config\)')).Count | Should -Be 2
    }

    It 'filters state from assets and other sensitive filenames from module and validation copies' {
        foreach ($name in @('custom.tfstate.backup', 'secrets.tfvars.json', 'saved.tfplan', 'credentials.json', '.env.local', 'private-key.pem')) {
            Set-Content -LiteralPath (Join-Path $script:source "infra/shared/$name") -Value 'not for validation'
            Set-Content -LiteralPath (Join-Path $script:source "infra/app/$name") -Value 'not for packaging'
        }
        New-Item -ItemType Directory -Path (Join-Path $script:source 'infra/app/.terraform'), (Join-Path $script:source 'infra/shared/.terraform') -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $script:source 'infra/shared/.terraform/state') -Value 'not for validation'
        Copy-AlmBuildTree -SourceRoot $script:source -DestinationRoot $script:stage -RelativePath 'infra/app' -ExcludeInfrastructureSecrets
        Copy-AlmBuildAsset -Config $script:config -SourceRoot $script:source -DestinationRoot $script:stage
        Test-Path -LiteralPath (Join-Path $script:stage 'infra/app/custom.tfstate.backup') | Should -BeFalse
        Test-Path -LiteralPath (Join-Path $script:stage 'infra/shared/custom.tfstate.backup') | Should -BeFalse
        Test-Path -LiteralPath (Join-Path $script:stage 'infra/shared/.terraform') | Should -BeFalse
        Test-Path -LiteralPath (Join-Path $script:stage 'infra/shared/credentials.json') | Should -BeTrue
        Test-Path -LiteralPath (Join-Path $script:stage 'infra/shared/secrets.tfvars.json') | Should -BeTrue
        Mock terraform {
            foreach ($path in @('../shared/.terraform', '../shared/credentials.json', '../shared/secrets.tfvars.json', '../shared/saved.tfplan', '../shared/custom.tfstate.backup', '../shared/.env.local', '../shared/private-key.pem')) {
                Test-Path -LiteralPath $path | Should -BeFalse
            }
            Test-Path -LiteralPath '../shared/main.tf' | Should -BeTrue
            $global:LASTEXITCODE = 0
        }
        Invoke-AlmInfrastructureValidation -Modules $script:modules -Config $script:config -ArtifactStagingDirectory $script:stage
    }

    It 'filters an explicitly listed file inside a Terraform runtime directory' {
        New-Item -ItemType Directory -Path (Join-Path $script:source 'infra/shared/.terraform') -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $script:source 'infra/shared/.terraform/state') -Value 'not for validation'
        $script:config.assets += 'infra/shared/.terraform/state'
        Copy-AlmBuildAsset -Config $script:config -SourceRoot $script:source -DestinationRoot $script:stage
        Mock terraform {
            Test-Path -LiteralPath '../shared/.terraform/state' | Should -BeFalse
            $global:LASTEXITCODE = 0
        }
        Invoke-AlmInfrastructureValidation -Modules $script:modules -Config $script:config -ArtifactStagingDirectory $script:stage
        Should -Invoke terraform -Times 2 -Exactly
        Test-Path -LiteralPath (Join-Path $script:stage 'infra/shared/.terraform/state') | Should -BeFalse
    }

    It 'omits explicitly listed Terraform state, backups and runtime directories during every asset copy' {
        $folder = Join-Path $script:source 'infra/shared'
        New-Item -ItemType Directory -Path (Join-Path $folder '.terraform') -Force | Out-Null
        foreach ($name in @('terraform.tfstate', 'custom.TFSTATE.backup', '.terraform/state', 'keep.txt')) {
            Set-Content -LiteralPath (Join-Path $folder $name) -Value 'fixture'
        }
        $script:config.assets = @(
            'infra/shared/terraform.tfstate', 'infra/shared/custom.TFSTATE.backup',
            'infra/shared/.terraform', 'infra/shared/.terraform/state', 'infra/shared'
        )
        Copy-AlmBuildAsset -Config $script:config -SourceRoot $script:source -DestinationRoot $script:stage
        Copy-AlmBuildAsset -Config $script:config -SourceRoot $script:source -DestinationRoot $script:stage
        foreach ($name in @('terraform.tfstate', 'custom.TFSTATE.backup', '.terraform')) {
            Test-Path -LiteralPath (Join-Path $script:stage "infra/shared/$name") | Should -BeFalse
        }
        Test-Path -LiteralPath (Join-Path $script:stage 'infra/shared/keep.txt') | Should -BeTrue
    }

    It 'preserves verbatim asset copying when no modules are configured' {
        New-Item -ItemType Directory -Path (Join-Path $script:source 'standalone/.terraform') -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $script:source 'standalone/terraform.tfstate') -Value 'fixture'
        Set-Content -LiteralPath (Join-Path $script:source 'standalone/.terraform/state') -Value 'fixture'
        foreach ($config in @(
            @{ assets = @('standalone') }
            @{ assets = @('standalone'); modules = @() }
            @{ assets = @('standalone'); modules = $null }
        )) {
            $destination = Join-Path $script:stage 'standalone'
            if (Test-Path -LiteralPath $destination) { Remove-Item -LiteralPath $destination -Recurse -Force }
            Copy-AlmBuildAsset -Config $config -SourceRoot $script:source -DestinationRoot $script:stage
            Test-Path -LiteralPath (Join-Path $destination 'terraform.tfstate') | Should -BeTrue
            Test-Path -LiteralPath (Join-Path $destination '.terraform/state') | Should -BeTrue
        }
    }

    It 'preserves asset contents for Bicep-only configurations' {
        Set-Content -LiteralPath (Join-Path $script:source 'infra/terraform.tfstate.backup') -Value 'fixture'
        New-Item -ItemType Directory -Path (Join-Path $script:source 'infra/.terraform') -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $script:source 'infra/.terraform/state') -Value 'fixture'
        $config = @{ modules = @([pscustomobject]@{ Type = 'bicep'; Source = 'infra/main.bicep' }); assets = @('infra') }
        Copy-AlmBuildAsset -Config $config -SourceRoot $script:source -DestinationRoot $script:stage
        Test-Path -LiteralPath (Join-Path $script:stage 'infra/terraform.tfstate.backup') | Should -BeTrue
        Test-Path -LiteralPath (Join-Path $script:stage 'infra/.terraform/state') | Should -BeTrue
        Test-Path -LiteralPath (Join-Path $script:stage 'infra/main.bicep') | Should -BeTrue
    }

    It 'cleans up and restores the working directory on Terraform failure' {
        Copy-AlmBuildAsset -Config $script:config -SourceRoot $script:source -DestinationRoot $script:stage
        $before = (Get-Location).Path
        Mock terraform {
            $script:validationPath = (Get-Location).Path
            $global:LASTEXITCODE = 1
        }
        { Invoke-AlmInfrastructureValidation -Modules $script:modules -Config $script:config -ArtifactStagingDirectory $script:stage } | Should -Throw '*failed validation*'
        (Get-Location).Path | Should -Be $before
        Test-Path -LiteralPath $script:validationPath | Should -BeFalse
    }

    It 'cleans the temporary tree when Terraform validate fails after init' {
        Copy-AlmBuildAsset -Config $script:config -SourceRoot $script:source -DestinationRoot $script:stage
        $before = (Get-Location).Path
        Mock terraform {
            param([Parameter(ValueFromRemainingArguments)][string[]]$Arguments)
            $script:validationPath = (Get-Location).Path
            $global:LASTEXITCODE = if ($Arguments[0] -eq 'validate') { 1 } else { 0 }
        }
        { Invoke-AlmInfrastructureValidation -Modules $script:modules -Config $script:config -ArtifactStagingDirectory $script:stage } | Should -Throw '*Terraform module*failed validation*'
        Should -Invoke terraform -Times 2 -Exactly
        (Get-Location).Path | Should -Be $before
        Test-Path -LiteralPath $script:validationPath | Should -BeFalse
    }

    It 'validates a Bicep directory containing main and rejects a directory without it' {
        Copy-AlmBuildTree -SourceRoot $script:source -DestinationRoot $script:stage -RelativePath 'infra' -ExcludeTerraformState
        $module = [pscustomobject]@{ Type = 'bicep'; Source = 'infra' }
        Invoke-AlmInfrastructureValidation -Modules @($module) -Config @{ assets = @() } -ArtifactStagingDirectory $script:stage
        Should -Invoke bicep -Times 1 -Exactly
        Remove-Item -LiteralPath (Join-Path $script:stage 'infra/main.bicep')
        { Invoke-AlmInfrastructureValidation -Modules @($module) -Config @{ assets = @() } -ArtifactStagingDirectory $script:stage } | Should -Throw '*exactly one main.bicep*'
    }

    It 'rejects a Terraform module that is not a directory' {
        $module = [pscustomobject]@{ Type = 'terraform'; Source = 'infra/main.bicep' }
        { Invoke-AlmInfrastructureValidation -Modules @($module) -Config @{ assets = @() } -ArtifactStagingDirectory $script:stage } | Should -Throw '*root module directory*'
    }

    It 'does not copy undeclared dependencies or unrelated repository files' {
        Set-Content -LiteralPath (Join-Path $script:source 'infra/undeclared.txt') -Value 'not selected'
        $script:config.assets = @()
        Mock bicep {
            param([Parameter(ValueFromRemainingArguments)][string[]]$Arguments)
            Test-Path -LiteralPath (Join-Path (Split-Path -Parent $Arguments[1]) 'shared.bicep') | Should -BeFalse
            $global:LASTEXITCODE = 1
        }
        { Invoke-AlmInfrastructureValidation -Modules $script:modules -Config $script:config -ArtifactStagingDirectory $script:stage } | Should -Throw '*Bicep module*failed validation*'
        Test-Path -LiteralPath (Join-Path $script:stage 'infra/undeclared.txt') | Should -BeFalse
        Test-Path -LiteralPath (Join-Path $script:stage 'infra/shared') | Should -BeFalse
        Should -Invoke terraform -Times 0
    }

    It 'rejects traversal and linked paths' {
        { Copy-AlmBuildTree -SourceRoot $script:source -DestinationRoot $script:stage -RelativePath $script:source } | Should -Throw '*relative to the repository*'
        { Copy-AlmBuildTree -SourceRoot $script:source -DestinationRoot $script:stage -RelativePath '../outside' } | Should -Throw '*inside the repository*'
        if (-not $IsWindows) {
            $link = Join-Path $script:source 'infra/shared/link'
            try {
                New-Item -ItemType SymbolicLink -Path $link -Target (Join-Path $script:source 'infra/main.bicep') | Out-Null
                { Copy-AlmBuildAsset -Config $script:config -SourceRoot $script:source -DestinationRoot $script:stage } | Should -Throw '*linked or reparse*'
            }
            finally { Remove-Item -LiteralPath $link -Force }
        }
    }

    It 'fails safely when files and directories collide in the staging tree' {
        Remove-Item -LiteralPath (Join-Path $script:stage 'infra/main.bicep')
        New-Item -ItemType Directory -Path (Join-Path $script:stage 'infra/main.bicep') -Force | Out-Null
        { Copy-AlmBuildTree -SourceRoot $script:source -DestinationRoot $script:stage -RelativePath 'infra/main.bicep' } | Should -Throw '*Cannot merge file*'
        Remove-Item -LiteralPath (Join-Path $script:stage 'infra/shared') -Recurse -Force -ErrorAction SilentlyContinue
        Set-Content -LiteralPath (Join-Path $script:stage 'infra/shared') -Value 'fixture'
        { Copy-AlmBuildTree -SourceRoot $script:source -DestinationRoot $script:stage -RelativePath 'infra/shared' } | Should -Throw '*Cannot merge directory*'
    }

    It 'refuses a staging directory inside a copied source directory' {
        $nested = Join-Path $script:source 'infra/output'
        New-Item -ItemType Directory -Path $nested -Force | Out-Null
        { Copy-AlmBuildTree -SourceRoot $script:source -DestinationRoot $nested -RelativePath 'infra' } | Should -Throw '*own directory tree*'
    }

    It 'copies assets before validation and refreshes them after packing' {
        $text = $script:buildAst.Extent.Text
        $early = $text.IndexOf('Copy-AlmBuildAsset -Config $config -Modules $resolvedModules -SourceRoot $SourceDirectory -DestinationRoot $ArtifactStagingDirectory -AllowMissing')
        $validation = $text.IndexOf('Invoke-AlmInfrastructureValidation -Modules @($resolvedModules)')
        $late = $text.LastIndexOf('Copy-AlmBuildAsset -Config $config -Modules $resolvedModules -SourceRoot $SourceDirectory -DestinationRoot $ArtifactStagingDirectory')
        $early | Should -BeGreaterThan 0
        $validation | Should -BeGreaterThan $early
        $late | Should -BeGreaterThan $validation
    }

    It 'protects overlapping assets during <FailurePoint> and retains declarative data' -TestCases @(
        @{ FailurePoint = 'validation' }
        @{ FailurePoint = 'final asset refresh' }
    ) {
        param($FailurePoint)
        Set-Content -LiteralPath (Join-Path $script:source 'alm-config.psd1') -Value @'
@{
    solutions = @(@{ name = 'Example'; solutionCheck = @{ enabled = $false } })
    build = @{ versionCollisionGuard = $false; parallel = $false }
    modules = @(
        @{ type = 'bicep'; path = 'infra/main.bicep'; scope = @{ type = 'resourceGroup'; subscriptionId = 'ALM_PACKAGING_SUB'; resourceGroup = 'ALM_PACKAGING_RG' } }
        @{ type = 'terraform'; path = 'infra/app'; scope = @{ type = 'resourceGroup'; subscriptionId = 'ALM_PACKAGING_SUB'; resourceGroup = 'ALM_PACKAGING_RG' } }
    )
    assets = @('infra', 'infra/app', 'infra/shared', 'data/records/nested')
    data = @(@{ tableName = 'example_record'; path = 'data/records' })
    hooks = @{}
}
'@
        New-Item -ItemType Directory -Path (Join-Path $script:source 'solutions/Example/Other') -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $script:source 'solutions/Example/Other/Solution.xml') -Value '<ImportExportXml />'
        New-Item -ItemType Directory -Path (Join-Path $script:source 'data/records/nested/.terraform') -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $script:source 'data/records/one.json') -Value '{}'
        Set-Content -LiteralPath (Join-Path $script:source 'data/records/nested/terraform.tfstate') -Value 'fixture'
        Set-Content -LiteralPath (Join-Path $script:source 'data/records/nested/.terraform/state') -Value 'fixture'
        New-Item -ItemType Directory -Path (Join-Path $script:source 'infra/shared/.terraform') -Force | Out-Null
        New-Item -ItemType Directory -Path (Join-Path $script:source 'infra/app/.terraform') -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $script:source 'infra/shared/terraform.tfstate.backup') -Value 'fixture'
        Set-Content -LiteralPath (Join-Path $script:source 'infra/shared/.terraform/state') -Value 'fixture'
        Set-Content -LiteralPath (Join-Path $script:source 'infra/app/terraform.tfstate') -Value 'fixture'
        Set-Content -LiteralPath (Join-Path $script:source 'infra/app/.terraform/state') -Value 'fixture'
        foreach ($name in @('private.tfvars', 'saved.tfplan', 'credentials.json', '.env.local')) {
            Set-Content -LiteralPath (Join-Path $script:source "infra/app/$name") -Value 'fixture'
        }
        Set-Content -LiteralPath (Join-Path $script:source 'infra/shared/credentials.json') -Value 'asset fixture'
        $previousSub = $env:ALM_PACKAGING_SUB
        $previousRg = $env:ALM_PACKAGING_RG
        $env:ALM_PACKAGING_SUB = 'example'
        $env:ALM_PACKAGING_RG = 'example'
        $previousStage = $env:ALM_PACKAGING_TEST_STAGE
        $previousSource = $env:ALM_PACKAGING_TEST_SOURCE
        $previousFailure = $env:ALM_PACKAGING_TEST_FAILURE
        $env:ALM_PACKAGING_TEST_STAGE = $script:stage
        $env:ALM_PACKAGING_TEST_SOURCE = $script:source
        $env:ALM_PACKAGING_TEST_FAILURE = $FailurePoint
        Mock Get-Command {
            [pscustomobject]@{ Parameters = @{} }
        } -ParameterFilter { $Name -eq 'Compress-DataverseSolutionFile' }
        Mock Get-Module {
            [pscustomobject]@{ Path = ''; Version = [version]'1.0'; PrivateData = @{} }
        } -ParameterFilter { $Name -eq 'Rnwood.Dataverse.Data.PowerShell' }
        Mock terraform {
            foreach ($path in @('infra/app/terraform.tfstate', 'infra/app/.terraform', 'infra/app/private.tfvars', 'infra/app/saved.tfplan', 'infra/app/credentials.json', 'infra/app/.env.local', 'infra/shared/terraform.tfstate.backup', 'infra/shared/.terraform', 'data/records/nested/terraform.tfstate', 'data/records/nested/.terraform')) {
                Test-Path -LiteralPath (Join-Path $env:ALM_PACKAGING_TEST_STAGE $path) | Should -BeFalse
            }
            Test-Path -LiteralPath (Join-Path $env:ALM_PACKAGING_TEST_STAGE 'infra/shared/credentials.json') | Should -BeTrue
            $global:LASTEXITCODE = if ($env:ALM_PACKAGING_TEST_FAILURE -eq 'validation') { 1 } else { 0 }
        }
        Mock Compress-DataverseSolutionFile {
            Set-Content -LiteralPath (Join-Path $env:ALM_PACKAGING_TEST_SOURCE 'infra/app/late.tfstate.backup') -Value 'fixture'
            Set-Content -LiteralPath (Join-Path $env:ALM_PACKAGING_TEST_SOURCE 'infra/app/late.tfvars') -Value 'fixture'
        }
        Mock Copy-Item {
            [System.IO.File]::Copy($LiteralPath, $Destination, $true)
        }
        Mock Copy-AlmSharedRuntime { throw 'stop after data copy' }
        try {
            $expectedError = if ($FailurePoint -eq 'validation') { '*Terraform module*failed validation*' } else { '*stop after data copy*' }
            { & $script:buildFile -SourceDirectory $script:source -ArtifactStagingDirectory $script:stage } | Should -Throw $expectedError
            Should -Invoke bicep -Times 1 -Exactly
            if ($FailurePoint -eq 'validation') {
                Should -Invoke terraform -Times 1 -Exactly
            }
            else {
                Should -Invoke terraform -Times 2 -Exactly
                Test-Path -LiteralPath (Join-Path $script:stage 'data/records/one.json') | Should -BeTrue
                Test-Path -LiteralPath (Join-Path $script:stage 'infra/app/late.tfstate.backup') | Should -BeFalse
                Test-Path -LiteralPath (Join-Path $script:stage 'infra/app/late.tfvars') | Should -BeFalse
            }
            Test-Path -LiteralPath (Join-Path $script:stage 'infra/app/terraform.tfstate') | Should -BeFalse
            Test-Path -LiteralPath (Join-Path $script:stage 'infra/app/.terraform') | Should -BeFalse
            Test-Path -LiteralPath (Join-Path $script:stage 'infra/app/private.tfvars') | Should -BeFalse
            Test-Path -LiteralPath (Join-Path $script:stage 'infra/app/saved.tfplan') | Should -BeFalse
            Test-Path -LiteralPath (Join-Path $script:stage 'infra/app/credentials.json') | Should -BeFalse
            Test-Path -LiteralPath (Join-Path $script:stage 'data/records/nested/terraform.tfstate') | Should -BeFalse
            Test-Path -LiteralPath (Join-Path $script:stage 'data/records/nested/.terraform') | Should -BeFalse
            Test-Path -LiteralPath (Join-Path $script:stage 'infra/shared/main.tf') | Should -BeTrue
            Test-Path -LiteralPath (Join-Path $script:stage 'infra/shared/terraform.tfstate.backup') | Should -BeFalse
            Test-Path -LiteralPath (Join-Path $script:stage 'infra/shared/.terraform') | Should -BeFalse
        }
        finally {
            $env:ALM_PACKAGING_SUB = $previousSub
            $env:ALM_PACKAGING_RG = $previousRg
            $env:ALM_PACKAGING_TEST_STAGE = $previousStage
            $env:ALM_PACKAGING_TEST_SOURCE = $previousSource
            $env:ALM_PACKAGING_TEST_FAILURE = $previousFailure
        }
    }
}
