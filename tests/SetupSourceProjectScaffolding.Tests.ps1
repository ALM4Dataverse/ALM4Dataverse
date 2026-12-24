BeforeAll {
    $repoRoot = Split-Path $PSScriptRoot -Parent
    . (Join-Path $repoRoot 'setup/setup-common.ps1')

    function New-TestScaffoldToolMockContent {
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Test helper writes isolated mock files under Pester TestDrive.')]
        param([string]$Root, [string]$FilePath, [string[]]$Arguments, [string]$WorkingDirectory)
        $null = @($Root, $FilePath, $Arguments, $WorkingDirectory)
        $leaf = ''
        $createViteIndex = -1
        for ($index = 0; $index -lt $Arguments.Count; $index++) {
            if ([string]$Arguments[$index] -match '^create-vite@') { $createViteIndex = $index; break }
        }
        $outputIndex = [array]::IndexOf($Arguments, '-o')
        if ($outputIndex -ge 0 -and ($outputIndex + 1) -lt $Arguments.Count) { $leaf = [string]$Arguments[$outputIndex + 1] }
        elseif ($createViteIndex -ge 0) {
            if (($createViteIndex + 1) -lt $Arguments.Count) { $leaf = [string]$Arguments[$createViteIndex + 1] }
        }
        elseif ($Arguments -contains 'degit@3.10.1') {
            $leaf = [string]$Arguments[$Arguments.Count - 1]
        }
        if ($FilePath -eq 'pac') {
            $project = Join-Path $WorkingDirectory $leaf
            New-Item -ItemType Directory -Path $project -Force | Out-Null
            [System.IO.File]::WriteAllText((Join-Path $project "$leaf.csproj"), '<Project Sdk="Microsoft.NET.Sdk"></Project>')
            [System.IO.File]::WriteAllText((Join-Path $project 'Plugin1.cs'), 'public class Plugin1 {}')
        }
        elseif ($FilePath -eq 'npm' -and $createViteIndex -ge 0) {
            $project = Join-Path $WorkingDirectory $leaf
            New-Item -ItemType Directory -Path (Join-Path $project 'src') -Force | Out-Null
            [System.IO.File]::WriteAllText((Join-Path $project 'package.json'), '{"name":"template","scripts":{"build":"vite build"},"devDependencies":{"vite":"^7.0.0"}}')
            [System.IO.File]::WriteAllText((Join-Path $project 'src/main.ts'), 'console.log("hello")')
            [System.IO.File]::WriteAllText((Join-Path $project 'README.md'), '# Template README')
            if ($Arguments -contains '--eslint') {
                [System.IO.File]::WriteAllText((Join-Path $project 'eslint.config.js'), 'export default []')
            }
        }
        elseif ($FilePath -eq 'npm' -and $Arguments -contains 'install') {
            [System.IO.File]::WriteAllText((Join-Path $WorkingDirectory 'package-lock.json'), '{"lockfileVersion":3}')
        }
        elseif ($FilePath -eq 'npx' -and $Arguments -contains 'degit@3.10.1') {
            $project = Join-Path $WorkingDirectory $leaf
            New-Item -ItemType Directory -Path (Join-Path $project 'src') -Force | Out-Null
            [System.IO.File]::WriteAllText((Join-Path $project 'package.json'), '{"name":"code-app","scripts":{"build":"tsc -b && vite build"},"dependencies":{"@microsoft/power-apps":"^1.2.5"}}')
            [System.IO.File]::WriteAllText((Join-Path $project 'eslint.config.js'), 'export default []')
            [System.IO.File]::WriteAllText((Join-Path $project 'README.md'), '# Microsoft template README')
            [System.IO.File]::WriteAllText((Join-Path $project 'src/App.tsx'), 'export default function App() { return null }')
        }
        elseif ($FilePath -eq 'npx' -and $Arguments -contains 'init') {
            [System.IO.File]::WriteAllText((Join-Path $WorkingDirectory 'power.config.json'), '{"appDisplayName":"Demo"}')
        }
    }
}

Describe 'Source project scaffolding helpers' {
    It 'validates scaffold paths and rejects traversal' {
        $root = Join-Path $TestDrive 'helper-repo'
        New-Item -ItemType Directory -Path $root -Force | Out-Null
        Resolve-SetupScaffoldTargetPath -RepositoryRoot $root -RelativePath 'plugins/Demo' | Should -Be 'plugins/Demo'
        { Resolve-SetupScaffoldTargetPath -RepositoryRoot $root -RelativePath '' } | Should -Throw '*required*'
        { Resolve-SetupScaffoldTargetPath -RepositoryRoot $root -RelativePath '../outside' } | Should -Throw '*repository-relative*'
        { Resolve-SetupScaffoldTargetPath -RepositoryRoot $root -RelativePath 'plugins/.git/hooks' } | Should -Throw '*repository-relative*'
        { Resolve-SetupScaffoldTargetPath -RepositoryRoot $root -RelativePath 'C:/outside' } | Should -Throw '*repository-relative*'
        { Resolve-SetupScaffoldTargetPath -RepositoryRoot $root -RelativePath '/outside' } | Should -Throw '*repository-relative*'
        { Resolve-SetupScaffoldTargetPath -RepositoryRoot $root -RelativePath '\outside' } | Should -Throw '*repository-relative*'
        { Resolve-SetupScaffoldTargetPath -RepositoryRoot $root -RelativePath '\\server\share\outside' } | Should -Throw '*repository-relative*'
        { Resolve-SetupScaffoldTargetPath -RepositoryRoot $root -RelativePath 'C:\outside' } | Should -Throw '*repository-relative*'
        { New-SetupPlaywrightScaffold -RepositoryRoot $root -Configuration @{ path = '.git/hooks' } } | Should -Throw '*repository-relative*'
    }

    It 'writes missing files and skips existing files without overwriting' {
        $root = Join-Path $TestDrive 'file-set'
        $result = New-SetupScaffoldFileSet -RootPath $root -Files ([ordered]@{
                'src/main.ts' = 'first'
                'README.md'   = 'readme'
            })
        $result.Created | Should -Contain 'src/main.ts'
        $again = New-SetupScaffoldFileSet -RootPath $root -Files ([ordered]@{
                'src/main.ts' = 'second'
                'new.txt'     = 'new'
            })
        $again.Skipped | Should -Contain 'src/main.ts'
        $again.Created | Should -Contain 'new.txt'
        Get-Content -LiteralPath (Join-Path $root 'src/main.ts') -Raw | Should -Be 'first'
        { New-SetupScaffoldFileSet -RootPath $root -Files ([ordered]@{ '../escape.txt' = 'no' }) } | Should -Throw '*relative*'
    }

    It 'creates dependency update configuration only when none exists' {
        $root = Join-Path $TestDrive 'dependency-config'
        New-Item -ItemType Directory -Path $root -Force | Out-Null
        $created = Add-SetupScaffoldDependencyUpdateConfig -RepositoryRoot $root
        $created.Action | Should -Be 'Created'
        Test-Path -LiteralPath (Join-Path $root 'renovate.json') | Should -BeTrue
        $content = Get-Content -LiteralPath (Join-Path $root 'renovate.json') -Raw | ConvertFrom-Json
        $content.extends | Should -Contain 'config:recommended'
        $preserved = Add-SetupScaffoldDependencyUpdateConfig -RepositoryRoot $root
        $preserved.Action | Should -Be 'Preserved'
        ($preserved.Warnings -join ' ') | Should -Match 'Confirm it covers the new project'

        $other = Join-Path $TestDrive 'dependency-config-existing'
        New-Item -ItemType Directory -Path (Join-Path $other '.github') -Force | Out-Null
        [System.IO.File]::WriteAllText((Join-Path $other '.github/dependabot.yml'), "version: 2`n")
        (Add-SetupScaffoldDependencyUpdateConfig -RepositoryRoot $other).Action | Should -Be 'Preserved'
    }

    It 'builds pinned non-interactive create-vite arguments' {
        $vanilla = Get-SetupScaffoldCreateViteArguments -Leaf 'web' -Template 'vanilla-ts'
        $vanilla | Should -Be @('exec', '--yes', '--', 'create-vite@9.4.2', 'web', '--template', 'vanilla-ts', '--no-immediate', '--no-interactive')
        $react = Get-SetupScaffoldCreateViteArguments -Leaf 'portal' -Template 'react-ts'
        $react | Should -Contain '--template'
        $react | Should -Contain 'react-ts'
        $react | Should -Contain '--eslint'
        $react | Should -Contain '--no-devtools'
        $react | Should -Contain '--no-interactive'
        @($react | Where-Object { $_ -eq '--' }).Count | Should -Be 1
    }

    It 'rejects invalid scaffold display names' {
        { Assert-SetupScaffoldDisplayName -Name ' ' -Label 'Name' } | Should -Throw '*required*'
        { Assert-SetupScaffoldDisplayName -Name ' sales ' -Label 'Name' } | Should -Throw '*whitespace*'
        { Assert-SetupScaffoldDisplayName -Name '..' -Label 'Name' } | Should -Throw '*invalid*'
        { Assert-SetupScaffoldDisplayName -Name '!!!' -Label 'Name' } | Should -Throw '*letter or digit*'
        Assert-SetupScaffoldDisplayName -Name 'Sales Workspace' -Label 'Name' | Should -Be 'Sales Workspace'
    }

    It 'updates generated package JSON and exposes analyzer defaults' {
        $root = Join-Path $TestDrive 'package-json'
        New-Item -ItemType Directory -Path $root -Force | Out-Null
        $packagePath = Join-Path $root 'package.json'
        [System.IO.File]::WriteAllText($packagePath, '{"name":"demo","scripts":{"build":"vite build"}}')
        Set-SetupScaffoldPackageJson -Path $packagePath -Scripts @{ lint = 'eslint .' } -Dependencies @{ react = '^19.0.0' } -DevDependencies @{ eslint = '^10.0.0' }
        $package = Get-Content -LiteralPath $packagePath -Raw | ConvertFrom-Json -AsHashtable
        $package.scripts.lint | Should -Be 'eslint .'
        $package.dependencies.react | Should -Be '^19.0.0'
        $metadata = Get-SetupScaffoldNpmAnalyzerPackageJson
        $metadata.AnalyzerPackage | Should -Be '@alm4dataverse/dataverse-analyzers'
        $metadata.EslintConfig | Should -Match "import dataverse from '@alm4dataverse/dataverse-analyzers'"

        $badPath = Join-Path $root 'missing.json'
        { Set-SetupScaffoldPackageJson -Path $badPath } | Should -Throw '*not found*'
        $arrayPath = Join-Path $root 'array.json'
        [System.IO.File]::WriteAllText($arrayPath, '[]')
        { Set-SetupScaffoldPackageJson -Path $arrayPath } | Should -Throw '*JSON object*'
    }

    It 'runs tools and reports missing tools or failures' {
        $root = Join-Path $TestDrive 'tool'
        New-Item -ItemType Directory -Path $root -Force | Out-Null
        { Invoke-SetupScaffoldTool -FilePath 'missing-scaffold-tool' -Arguments @() -WorkingDirectory $root } | Should -Throw '*was not found on PATH*'
        { Invoke-SetupScaffoldTool -FilePath 'git' -Arguments @('--version') -WorkingDirectory (Join-Path $root 'missing') } | Should -Throw '*does not exist*'
        $output = Invoke-SetupScaffoldTool -FilePath 'git' -Arguments @('--version') -WorkingDirectory $root
        $output | Should -Not -BeNullOrEmpty
    }

    It 'builds a common scaffold result object' {
        $result = New-SetupScaffoldProjectResult -Kind 'Demo' -ProjectPath 'demo' -Created @('a') -Skipped @('b') -Warnings @('w') -CodeSitePath 'demo'
        $result.Kind | Should -Be 'Demo'
        $result.Created | Should -Be @('a')
        $result.Skipped | Should -Be @('b')
        $result.Warnings | Should -Be @('w')
        $result.CodeSitePath | Should -Be 'demo'
    }
}

Describe 'Plug-in and component scaffolds' {
    BeforeEach {
        Mock Invoke-SetupScaffoldTool { New-TestScaffoldToolMockContent -Root $TestDrive -FilePath $FilePath -Arguments $Arguments -WorkingDirectory $WorkingDirectory }
    }

    It 'creates a plug-in package with analyzer and test configuration' {
        $root = Join-Path $TestDrive 'plugin-repo'
        New-Item -ItemType Directory -Path $root -Force | Out-Null
        $result = New-SetupPluginSourceScaffold -RepositoryRoot $root -ProjectPath 'plugins/Contoso.Plugins'
        $result.ProjectPath | Should -Be 'plugins/Contoso.Plugins'
        Get-Content -LiteralPath (Join-Path $root 'plugins/Contoso.Plugins/Directory.Build.props') -Raw | Should -Match 'ALM4Dataverse.DataverseAnalyzers'
        Get-Content -LiteralPath (Join-Path $root 'plugins/Contoso.Plugins/Directory.Build.props') -Raw | Should -Match 'EnableNETAnalyzers'
        Test-Path -LiteralPath (Join-Path $root 'plugins/Contoso.Plugins/tests/Contoso.Plugins.Tests/Contoso.Plugins.Tests.csproj') | Should -BeTrue
        $result.Mapping.source | Should -Be 'plugins/Contoso.Plugins/bin/Release/Contoso.Plugins.1.0.0.nupkg'
        $result.Mapping.buildCommand.executable | Should -Be 'dotnet'
        $result.Created | Should -Contain 'Directory.Build.props'
        $result.Created | Should -Contain 'Directory.Build.targets'
        Get-Content -LiteralPath (Join-Path $root 'plugins/Contoso.Plugins/Directory.Build.targets') -Raw | Should -Match 'Compile Remove="tests/\*\*/\*\.cs"'
        $result.Created | Should -Not -Contain 'plugins/Contoso.Plugins/Directory.Build.props'
        $result.DependencyUpdateConfig.Action | Should -Be 'Created'
        Should -Invoke Invoke-SetupScaffoldTool -Times 1 -Exactly -ParameterFilter { $FilePath -eq 'pac' -and $Arguments -contains 'plugin' }
        Test-Path -LiteralPath (Join-Path $root 'renovate.json') | Should -BeTrue
    }

    It 'creates an assembly with signing skipped and rejects existing or invalid projects' {
        $root = Join-Path $TestDrive 'plugin-assembly-repo'
        New-Item -ItemType Directory -Path $root -Force | Out-Null
        $result = New-SetupPluginSourceScaffold -RepositoryRoot $root -ProjectPath 'plugins/Contoso.Plugin' -Kind Assembly -SkipSigning
        $result.Mapping.source | Should -Be 'plugins/Contoso.Plugin/bin/Release/net48/Contoso.Plugin.dll'
        Should -Invoke Invoke-SetupScaffoldTool -Times 1 -Exactly -ParameterFilter { $Arguments -contains '--skip-signing' }

        { New-SetupPluginSourceScaffold -RepositoryRoot $root -ProjectPath 'plugins/Contoso.Plugin' -Kind Package } | Should -Throw '*already contains files*'
        { New-SetupPluginSourceScaffold -RepositoryRoot $root -ProjectPath 'plugins/bad-name' -Kind Package } | Should -Throw '*C# namespace*'
        $whatIf = New-SetupPluginSourceScaffold -RepositoryRoot $root -ProjectPath 'plugins/Another.Plugin' -WhatIf
        $whatIf.Created | Should -HaveCount 0
    }

    It 'creates a static web resource with a folder mapping' {
        $root = Join-Path $TestDrive 'static-web-repo'
        New-Item -ItemType Directory -Path $root -Force | Out-Null
        $result = New-SetupWebResourceScaffold -RepositoryRoot $root -ProjectPath 'webresources/contoso' -Name 'contoso' -Kind Static
        Test-Path -LiteralPath (Join-Path $root 'webresources/contoso/index.html') | Should -BeTrue
        $result.Mapping.type | Should -Be 'Folder'
        $result.Mapping.source | Should -Be 'webresources/contoso'
        $result.Mapping.destination | Should -Be 'WebResources\contoso'
    }

    It 'creates a bundled web resource with analyzer, test and build mapping' {
        $root = Join-Path $TestDrive 'bundled-web-repo'
        New-Item -ItemType Directory -Path $root -Force | Out-Null
        $result = New-SetupWebResourceScaffold -RepositoryRoot $root -ProjectPath 'webresources/site' -Name 'site' -Kind Bundled -Template 'vanilla-ts'
        $package = Get-Content -LiteralPath (Join-Path $root 'webresources/site/package.json') -Raw | ConvertFrom-Json -AsHashtable
        $package.scripts.lint | Should -Be 'eslint .'
        $package.devDependencies.'@alm4dataverse/dataverse-analyzers' | Should -Not -BeNullOrEmpty
        Test-Path -LiteralPath (Join-Path $root 'webresources/site/eslint.config.mjs') | Should -BeTrue
        Test-Path -LiteralPath (Join-Path $root 'webresources/site/src/scaffold.test.ts') | Should -BeTrue
        Get-Content -LiteralPath (Join-Path $root 'webresources/site/README.md') -Raw | Should -Match 'Bundled Dataverse web resource starter'
        $result.Created | Should -Contain 'package.json'
        $result.Created | Should -Contain 'package-lock.json'
        $result.Created | Should -Contain 'src/scaffold.test.ts'
        $result.Mapping.source | Should -Be 'webresources/site/dist'
        $result.Mapping.buildCommand.workingDirectory | Should -Be 'webresources/site'
        Should -Invoke Invoke-SetupScaffoldTool -Times 1 -Exactly -ParameterFilter {
            $FilePath -eq 'npm' -and $Arguments[0] -eq 'exec' -and $Arguments -contains 'create-vite@9.4.2' -and $Arguments -contains '--template' -and $Arguments -contains 'vanilla-ts' -and $Arguments -contains '--no-interactive' -and @($Arguments | Where-Object { $_ -eq '--' }).Count -eq 1
        }
    }

    It 'creates a React bundled web resource without the template linter and warns when update config is preserved' {
        $root = Join-Path $TestDrive 'bundled-react-web-repo'
        New-Item -ItemType Directory -Path $root -Force | Out-Null
        [System.IO.File]::WriteAllText((Join-Path $root 'renovate.json'), '{"extends":["config:recommended"]}')
        $result = New-SetupWebResourceScaffold -RepositoryRoot $root -ProjectPath 'webresources/site' -Name 'site' -Kind Bundled -Template 'react-ts'
        Test-Path -LiteralPath (Join-Path $root 'webresources/site/eslint.config.js') | Should -BeFalse
        Test-Path -LiteralPath (Join-Path $root 'webresources/site/eslint.config.mjs') | Should -BeTrue
        $result.DependencyUpdateConfig.Action | Should -Be 'Preserved'
        ($result.Warnings -join ' ') | Should -Match 'Confirm it covers the new project'
        Should -Invoke Invoke-SetupScaffoldTool -Times 1 -Exactly -ParameterFilter { $Arguments -contains 'react-ts' -and $Arguments -contains '--eslint' -and $Arguments -contains '--no-devtools' }
    }

    It 'creates a code site with Microsoft configuration and bundle cleanup' {
        $root = Join-Path $TestDrive 'code-site-repo'
        New-Item -ItemType Directory -Path $root -Force | Out-Null
        $result = New-SetupCodeSiteScaffold -RepositoryRoot $root -ProjectPath 'code-sites/portal' -SiteName 'Customer portal' -Template 'react-ts'
        $config = Get-Content -LiteralPath (Join-Path $root 'code-sites/portal/powerpages.config.json') -Raw | ConvertFrom-Json
        $config.siteName | Should -Be 'Customer portal'
        $config.compiledPath | Should -Be 'dist'
        $config.defaultLandingPage | Should -Be 'index.html'
        Test-Path -LiteralPath (Join-Path $root 'code-sites/portal/scripts/postbuild.js') | Should -BeTrue
        Test-Path -LiteralPath (Join-Path $root 'code-sites/portal/package-lock.json') | Should -BeTrue
        Test-Path -LiteralPath (Join-Path $root 'code-sites/portal/eslint.config.js') | Should -BeFalse
        Get-Content -LiteralPath (Join-Path $root 'code-sites/portal/README.md') -Raw | Should -Match 'Power Pages code site starter'
        $result.Created | Should -Contain 'package-lock.json'
        $result.CodeSitePath | Should -Be 'code-sites/portal'
    }

    It 'creates a code app and reports initialization guidance without an environment' {
        $root = Join-Path $TestDrive 'code-app-repo'
        New-Item -ItemType Directory -Path $root -Force | Out-Null
        $result = New-SetupCodeAppScaffold -RepositoryRoot $root -ProjectPath 'code-apps/demo' -DisplayName 'Demo App'
        $package = Get-Content -LiteralPath (Join-Path $root 'code-apps/demo/package.json') -Raw | ConvertFrom-Json -AsHashtable
        $package.devDependencies.'@microsoft/power-apps-cli' | Should -Be '^1.6.0'
        Test-Path -LiteralPath (Join-Path $root 'code-apps/demo/eslint.config.js') | Should -BeFalse
        Test-Path -LiteralPath (Join-Path $root 'code-apps/demo/eslint.config.mjs') | Should -BeTrue
        Get-Content -LiteralPath (Join-Path $root 'code-apps/demo/README.md') -Raw | Should -Match 'Power Apps Code App starter'
        $result.Created | Should -Contain 'package.json'
        $result.Created | Should -Contain 'package-lock.json'
        $result.Mapping | Should -BeNullOrEmpty
        ($result.Warnings -join ' ') | Should -Match 'pa app init'
        Should -Invoke Invoke-SetupScaffoldTool -Times 1 -Exactly -ParameterFilter { $FilePath -eq 'npx' -and $Arguments -contains 'degit@3.10.1' }
    }

    It 'initializes a code app when an environment is supplied and notes failures' {
        $root = Join-Path $TestDrive 'code-app-init-repo'
        New-Item -ItemType Directory -Path $root -Force | Out-Null
        $result = New-SetupCodeAppScaffold -RepositoryRoot $root -ProjectPath 'code-apps/demo' -DisplayName 'Demo App' -EnvironmentId '00000000-0000-0000-0000-000000000001' -Description 'Demo'
        $result.Mapping.Kind | Should -Be 'CodeApp'
        $result.Warnings | Should -HaveCount 0

        $root2 = Join-Path $TestDrive 'code-app-warning-repo'
        New-Item -ItemType Directory -Path $root2 -Force | Out-Null
        Mock Invoke-SetupScaffoldTool {
            if ($Arguments -contains 'init') { throw 'sign-in required' }
            New-TestScaffoldToolMockContent -Root $TestDrive -FilePath $FilePath -Arguments $Arguments -WorkingDirectory $WorkingDirectory
        }
        $failed = New-SetupCodeAppScaffold -RepositoryRoot $root2 -ProjectPath 'code-apps/demo' -DisplayName 'Demo App' -EnvironmentId 'env-id'
        ($failed.Warnings -join ' ') | Should -Match 'sign-in required'
    }

    It 'creates module, SharePoint, Fabric and hook starters' {
        $root = Join-Path $TestDrive 'other-repo'
        New-Item -ItemType Directory -Path $root -Force | Out-Null
        $bicep = New-SetupModuleSourceScaffold -RepositoryRoot $root -ProjectPath 'infra/main' -Type bicep -ScopeType subscription -Name 'main'
        $bicepSource = Get-Content -LiteralPath (Join-Path $root 'infra/main/main.bicep') -Raw
        $bicepSource | Should -Match "targetScope = 'subscription'"
        $bicepSource | Should -Match 'deployment\(\)\.location'
        $bicep.Module.path | Should -Be 'infra/main/main.bicep'

        $terraform = New-SetupModuleSourceScaffold -RepositoryRoot $root -ProjectPath 'infra/network' -Type terraform -ScopeType resourceGroup -Name 'network'
        Get-Content -LiteralPath (Join-Path $root 'infra/network/main.tf') -Raw | Should -Match 'required_version'
        $terraform.Module.type | Should -Be 'terraform'

        $sp = New-SetupSharePointTemplateScaffold -RepositoryRoot $root -ProjectPath 'sharepoint/site' -Name 'site'
        Test-Path -LiteralPath (Join-Path $root 'sharepoint/site/site.xml') | Should -BeTrue
        $sp.SharePointSet.name | Should -Be 'site'

        $fabric = New-SetupFabricWorkspaceScaffold -RepositoryRoot $root -ProjectPath 'fabric/sales' -Name 'Sales Workspace'
        $fabric.FabricWorkspace.workspaceIdEnvironmentVariable | Should -Be 'FABRIC_WORKSPACE_SALES_WORKSPACE'
        Test-Path -LiteralPath (Join-Path $root 'fabric/sales/README.md') | Should -BeTrue

        $hook = New-SetupHookScriptScaffold -RepositoryRoot $root -ScriptPath 'hooks/preDeploy.ps1' -Stage 'preDeploy'
        Test-Path -LiteralPath (Join-Path $root 'hooks/preDeploy.ps1') | Should -BeTrue
        $hook.Hook.AssetPath | Should -Be 'hooks/preDeploy.ps1'
        { New-SetupHookScriptScaffold -RepositoryRoot $root -ScriptPath 'hooks/readme.txt' -Stage 'preDeploy' } | Should -Throw '*.ps1*'
        { New-SetupHookScriptScaffold -RepositoryRoot $root -ScriptPath 'hooks/bogus.ps1' -Stage 'bogus' } | Should -Throw '*Unknown hook stage*'
    }

    It 'keeps generated projects compliant with shared static-analysis and dependency warnings' {
        $defaults = Import-PowerShellDataFile -LiteralPath (Join-Path $repoRoot 'alm-config-defaults.psd1')
        $configuration = @{ solutions = @(); staticAnalysis = @{ ecosystems = $defaults.staticAnalysis.ecosystems } }

        $root = Join-Path $TestDrive 'warning-repo'
        New-Item -ItemType Directory -Path $root -Force | Out-Null
        $null = New-SetupPluginSourceScaffold -RepositoryRoot $root -ProjectPath 'plugins/Compliant.Plugins'
        $null = New-SetupWebResourceScaffold -RepositoryRoot $root -ProjectPath 'webresources/compliant' -Name 'compliant' -Kind Bundled
        $null = New-SetupCodeSiteScaffold -RepositoryRoot $root -ProjectPath 'code-sites/compliant' -SiteName 'Compliant'
        $null = New-SetupCodeAppScaffold -RepositoryRoot $root -ProjectPath 'code-apps/compliant' -DisplayName 'Compliant'
        $null = New-SetupPlaywrightScaffold -RepositoryRoot $root -Configuration @{ path = 'tests/playwright' }
        $facts = Get-AlmRepositoryDiagnosticFact -Configuration $configuration -RepositoryRoot $root
        $findings = @(Get-AlmConfigurationDiagnostic -Configuration $configuration -RepositoryRoot $root -Facts $facts |
                Where-Object { $_.Code -match '^ALM-1(0[0-9]|1[0-7])$' })
        ($findings | ForEach-Object { "$($_.Code): $($_.Message)" }) -join '; ' | Should -BeNullOrEmpty
    }

    It 'rejects invalid names and non-empty targets for component scaffolds' {
        $root = Join-Path $TestDrive 'invalid-repo'
        New-Item -ItemType Directory -Path $root -Force | Out-Null
        { New-SetupWebResourceScaffold -RepositoryRoot $root -ProjectPath 'web/bad' -Name 'bad/name' -Kind Static } | Should -Throw '*invalid*'
        { New-SetupWebResourceScaffold -RepositoryRoot $root -ProjectPath 'web/bad' -Name "O'Brien" -Kind Static } | Should -Throw '*may contain only*'
        { New-SetupWebResourceScaffold -RepositoryRoot $root -ProjectPath 'web/bad' -Name 'bad name' -Kind Static } | Should -Throw '*letters*'
        { New-SetupCodeSiteScaffold -RepositoryRoot $root -ProjectPath 'sites/demo' -SiteName ' ' } | Should -Throw '*required*'
        { New-SetupCodeAppScaffold -RepositoryRoot $root -ProjectPath 'apps/demo' -DisplayName ' ' } | Should -Throw '*required*'
        { New-SetupModuleSourceScaffold -RepositoryRoot $root -ProjectPath 'infra/demo' -Name 'bad name' -Type bicep } | Should -Throw '*invalid*'
        { New-SetupSharePointTemplateScaffold -RepositoryRoot $root -ProjectPath 'sharepoint/demo' -Name 'bad/name' } | Should -Throw '*invalid*'
        { New-SetupSharePointTemplateScaffold -RepositoryRoot $root -ProjectPath 'sharepoint/demo' -Name '..' } | Should -Throw '*invalid*'
        { New-SetupFabricWorkspaceScaffold -RepositoryRoot $root -ProjectPath 'fabric/demo' -Name 'bad/name' } | Should -Throw '*invalid*'
        { New-SetupFabricWorkspaceScaffold -RepositoryRoot $root -ProjectPath 'fabric/demo' -Name '!!!' } | Should -Throw '*letter or digit*'

        foreach ($existingPath in @('infra/existing', 'sharepoint/existing', 'fabric/existing')) {
            New-Item -ItemType Directory -Path (Join-Path $root $existingPath) -Force | Out-Null
            [System.IO.File]::WriteAllText((Join-Path $root "$existingPath/existing.txt"), 'keep')
        }
        { New-SetupModuleSourceScaffold -RepositoryRoot $root -ProjectPath 'infra/existing' -Type bicep } | Should -Throw '*already contains files*'
        { New-SetupSharePointTemplateScaffold -RepositoryRoot $root -ProjectPath 'sharepoint/existing' -Name 'existing' } | Should -Throw '*already contains files*'
        { New-SetupFabricWorkspaceScaffold -RepositoryRoot $root -ProjectPath 'fabric/existing' -Name 'existing' } | Should -Throw '*already contains files*'

        $null = New-SetupHookScriptScaffold -RepositoryRoot $root -ScriptPath 'hooks/demo.ps1' -Stage 'preDeploy'
        { New-SetupHookScriptScaffold -RepositoryRoot $root -ScriptPath 'hooks/demo.ps1' -Stage 'preDeploy' } | Should -Throw '*already exists*'
    }
}

Describe 'Scaffold actions in setup editors' {
    BeforeEach {
        $script:menuChoices = [System.Collections.Generic.Queue[object]]::new()
        $script:textChoices = [System.Collections.Generic.Queue[string]]::new()
        Mock Select-FromMenu {
            if ($script:menuChoices.Count -eq 0) { throw "Unexpected menu: $Title" }
            $choice = $script:menuChoices.Dequeue()
            if ($null -eq $choice) { return $null }
            if ($choice -is [int]) { return $choice }
            $matchedIndexes = @(for ($index = 0; $index -lt @($Items).Count; $index++) { if ([string]$Items[$index] -like "$choice*") { $index } })
            if ($matchedIndexes.Count -ne 1) { throw "Choice '$choice' matched $($matchedIndexes.Count) items in '$Title'." }
            return $matchedIndexes[0]
        }
        Mock Read-TextWithDefault {
            if ($script:textChoices.Count -eq 0) { return $DefaultValue }
            return $script:textChoices.Dequeue()
        }
        Mock Read-YesNo { $false }
        Mock Write-Section {}
        Mock Write-Host {}
        Mock Get-SetupMenuRowAction { $null }
    }

    It 'scaffolds all component project types from the component mapping editor' {
        $root = Join-Path $TestDrive 'editor-component-repo'
        New-Item -ItemType Directory -Path $root -Force | Out-Null
        Mock Invoke-SetupScaffoldTool { New-TestScaffoldToolMockContent -Root $TestDrive -FilePath $FilePath -Arguments $Arguments -WorkingDirectory $WorkingDirectory }
        Mock Show-SetupComponentMappingTable {}
        Mock Read-YesNo { $false }
        $solution = @{ name = 'Contoso'; mappings = @(); codeApps = @(); codeSites = @() }
        $script:menuChoices.Enqueue('Scaffold plug-in project'); $script:menuChoices.Enqueue('Contoso'); $script:menuChoices.Enqueue('Plug-in package'); $script:menuChoices.Enqueue('Done')
        $script:textChoices.Enqueue('plugins/Contoso.Plugins')
        $plugin = Invoke-SetupComponentMappingEditor -SolutionEntries @($solution) -RepositoryRoot $root -HelpDocRelativePath 'docs/config/alm-config.md' -HelpRef main
        $plugin.SolutionEntries[0].mappings[0].source | Should -Be 'plugins/Contoso.Plugins/bin/Release/Contoso.Plugins.1.0.0.nupkg'

        $script:menuChoices.Enqueue('Scaffold web resource project'); $script:menuChoices.Enqueue('Contoso'); $script:menuChoices.Enqueue('Static HTML'); $script:menuChoices.Enqueue('Done')
        $script:textChoices.Enqueue('webresources/site'); $script:textChoices.Enqueue('site')
        $web = Invoke-SetupComponentMappingEditor -SolutionEntries $plugin.SolutionEntries -RepositoryRoot $root -HelpDocRelativePath 'docs/config/alm-config.md' -HelpRef main
        $web.SolutionEntries[0].mappings[1].source | Should -Be 'webresources/site'

        $script:menuChoices.Enqueue('Scaffold Code App project'); $script:menuChoices.Enqueue('Contoso'); $script:menuChoices.Enqueue('Done')
        $script:textChoices.Enqueue('code-apps/demo'); $script:textChoices.Enqueue('Demo'); $script:textChoices.Enqueue('env-id')
        $app = Invoke-SetupComponentMappingEditor -SolutionEntries $web.SolutionEntries -RepositoryRoot $root -HelpDocRelativePath 'docs/config/alm-config.md' -HelpRef main
        $app.SolutionEntries[0].codeApps | Should -Contain 'code-apps/demo'

        $script:menuChoices.Enqueue('Scaffold Code Site project'); $script:menuChoices.Enqueue('Contoso'); $script:menuChoices.Enqueue('React TypeScript'); $script:menuChoices.Enqueue('Done')
        $script:textChoices.Enqueue('code-sites/demo'); $script:textChoices.Enqueue('Demo Site')
        $site = Invoke-SetupComponentMappingEditor -SolutionEntries $app.SolutionEntries -RepositoryRoot $root -HelpDocRelativePath 'docs/config/alm-config.md' -HelpRef main
        $site.SolutionEntries[0].codeSites | Should -Contain 'code-sites/demo'
    }

    It 'scaffolds modules, SharePoint templates, Fabric workspaces and hook scripts from their editors' {
        $root = Join-Path $TestDrive 'editor-other-repo'
        New-Item -ItemType Directory -Path $root -Force | Out-Null
        $configuration = [pscustomobject]@{ Modules = @(); ShapeError = '' }
        $script:menuChoices.Enqueue('Scaffold Bicep module'); $script:menuChoices.Enqueue('subscription'); $script:menuChoices.Enqueue('Done')
        $script:textChoices.Enqueue('infra/main')
        Invoke-SetupModuleEditor -Configuration $configuration -RepositoryRoot $root -HelpDocRelativePath 'docs/usage/adding-azure-resources.md' -HelpRef main | Should -BeTrue
        $configuration.Modules[0].type | Should -Be 'bicep'
        $configuration.Modules[0].scope.type | Should -Be 'subscription'

        $script:menuChoices.Enqueue('Scaffold Terraform module'); $script:menuChoices.Enqueue('resourceGroup'); $script:menuChoices.Enqueue('Done')
        $script:textChoices.Enqueue('infra/terraform')
        $null = Invoke-SetupModuleEditor -Configuration $configuration -RepositoryRoot $root -HelpDocRelativePath 'docs/usage/adding-azure-resources.md' -HelpRef main
        $configuration.Modules[1].type | Should -Be 'terraform'

        $sharePoint = [pscustomobject]@{ SiteUrlEnvironmentVariable = 'SHAREPOINT_SITE_URL'; Sets = @() }
        $script:menuChoices.Enqueue('Scaffold template set'); $script:menuChoices.Enqueue('Done')
        $script:textChoices.Enqueue('site'); $script:textChoices.Enqueue('sharepoint/site')
        $spResult = Invoke-SetupSharePointPnpEditor -Configuration $sharePoint -RepositoryRoot $root -HelpDocRelativePath 'docs/usage/sharepoint-pnp-templates.md' -HelpRef main
        $spResult.Configuration.Sets[0].name | Should -Be 'site'

        $fabricConfiguration = [pscustomobject]@{ FabricCliVersion = ''; Workspaces = @(); AdditionalFabricSettings = [ordered]@{} }
        $script:menuChoices.Enqueue('Scaffold Fabric workspace'); $script:menuChoices.Enqueue('Done')
        $script:textChoices.Enqueue('sales'); $script:textChoices.Enqueue('fabric/sales')
        $fabricResult = Invoke-SetupFabricEditor -Configuration $fabricConfiguration -RepositoryRoot $root -HelpDocRelativePath 'docs/usage/powerbi-fabric.md' -HelpRef main
        $fabricResult.Configuration.Workspaces[0].name | Should -Be 'sales'

        $hookConfiguration = [pscustomobject]@{ Assets = @(); Hooks = [ordered]@{} }
        $script:menuChoices.Enqueue('Scaffold a hook script'); $script:menuChoices.Enqueue('Back to assets and hooks')
        $script:textChoices.Enqueue('hooks/preDeploy.ps1')
        Invoke-SetupDeploymentHookStageMenu -Stage 'preDeploy' -RepositoryRoot $root -Configuration $hookConfiguration -HelpDocRelativePath 'docs/usage/writing-hooks.md' -HelpRef main
        $hookConfiguration.Hooks['preDeploy'] | Should -Contain 'hooks/preDeploy.ps1'
        $hookConfiguration.Assets | Should -Contain 'hooks/preDeploy.ps1'
    }
}
