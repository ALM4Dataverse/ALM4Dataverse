[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Test fixtures create isolated temporary repositories under Pester TestDrive.')]
param()

BeforeAll {
    $script:repoRoot = Split-Path $PSScriptRoot -Parent
    $env:ALM4D_CLI_TESTING = '1'
    Import-Module (Join-Path $script:repoRoot 'cli/Alm4Dataverse.Cli.psd1') -Force
    $script:moduleName = 'Alm4Dataverse.Cli'

    function New-ScaffoldCliRepository {
        $path = Join-Path $TestDrive ("scaffold-cli-" + [guid]::NewGuid().ToString('n'))
        $null = New-Item -ItemType Directory -Path $path -Force
        @'
@{
    provider = 'GitHub'
    repository = 'acme/shared'
    ref = 'main'
    branches = @{}
    solutions = @()
}
'@ | Set-Content -LiteralPath (Join-Path $path 'alm-config.psd1')
        & git -C $path init --quiet | Out-Null
        & git -C $path config user.name 'Fixture'
        & git -C $path config user.email 'fixture@example.invalid'
        & git -C $path add -- alm-config.psd1 | Out-Null
        & git -C $path commit --quiet -m 'Initial configuration' | Out-Null
        return $path
    }
}

AfterAll {
    Remove-Item Env:\ALM4D_CLI_TESTING -ErrorAction SilentlyContinue
}

Describe 'alm4d scaffold commands' {
    BeforeEach {
        $script:State = Join-Path $TestDrive ("state-" + [guid]::NewGuid().ToString('n'))
        $script:Repo = New-ScaffoldCliRepository
    }

    It 'exposes scaffold commands and options in schema and help' {
        $schema = Invoke-Alm4dCli -Arguments @('schema', '--output', 'json') -StateDir $script:State
        $schema.ExitCode | Should -Be 0
        $commands = @($schema.Envelope.data.commands | Where-Object { $_.command -like 'scaffold *' })
        $commands.Count | Should -Be 9
        $plugin = @($commands | Where-Object command -eq 'scaffold plugin')[0]
        $plugin.options.kind | Should -Be 'String'
        $plugin.options.'skip-signing' | Should -Be 'Bool'
        $codeSite = @($commands | Where-Object command -eq 'scaffold code-site')[0]
        $codeSite.options.'site-name' | Should -Be 'String'
        $hook = @($commands | Where-Object command -eq 'scaffold hook')[0]
        $hook.options.stage | Should -Be 'String'

        $help = Invoke-Alm4dCli -Arguments @('help', 'scaffold', 'plugin') -StateDir $script:State
        $help.ExitCode | Should -Be 0
        ($help.Output -join "`n") | Should -Match 'Usage: alm4d scaffold plugin'
    }

    It 'scaffolds a static web resource and reports mapping metadata' {
        $result = Invoke-Alm4dCli -Arguments @('scaffold', 'web-resource', 'webresources/site', '--name', 'site', '--kind', 'static', '--local', $script:Repo, '--output', 'json') -StateDir $script:State
        $result.ExitCode | Should -Be 0
        $result.Envelope.data.created | Should -Contain 'index.html'
        $result.Envelope.data.mapping.destination | Should -Be 'WebResources\site'
        Test-Path -LiteralPath (Join-Path $script:Repo 'webresources/site/index.html') | Should -BeTrue
        Test-Path -LiteralPath (Join-Path $script:Repo 'renovate.json') | Should -BeTrue
    }

    It 'scaffolds module and hook starters' {
        $module = Invoke-Alm4dCli -Arguments @('scaffold', 'module', 'infra/network', '--type', 'terraform', '--scope-type', 'subscription', '--name', 'network', '--local', $script:Repo, '--output', 'json') -StateDir $script:State
        $module.ExitCode | Should -Be 0
        $module.Envelope.data.module.path | Should -Be 'infra/network/main.tf'
        Test-Path -LiteralPath (Join-Path $script:Repo 'infra/network/main.tf') | Should -BeTrue

        $hook = Invoke-Alm4dCli -Arguments @('scaffold', 'hook', 'hooks/preDeploy.ps1', '--stage', 'preDeploy', '--local', $script:Repo, '--output', 'json') -StateDir $script:State
        $hook.ExitCode | Should -Be 0
        $hook.Envelope.data.hook.AssetPath | Should -Be 'hooks/preDeploy.ps1'
        Test-Path -LiteralPath (Join-Path $script:Repo 'hooks/preDeploy.ps1') | Should -BeTrue

        $missingStage = Invoke-Alm4dCli -Arguments @('scaffold', 'hook', 'hooks/other.ps1', '--local', $script:Repo, '--output', 'json') -StateDir $script:State
        $missingStage.ExitCode | Should -Be 2
        $missingStage.Envelope.errors[0].code | Should -Be 'missing_option'

        $badStage = Invoke-Alm4dCli -Arguments @('scaffold', 'hook', 'hooks/bad.ps1', '--stage', 'bogus', '--local', $script:Repo, '--output', 'json') -StateDir $script:State
        $badStage.ExitCode | Should -Be 2
        $badStage.Envelope.errors[0].code | Should -Be 'scaffold_failed'
        $badStage.Envelope.errors[0].message | Should -Match 'Unknown hook stage'
    }

    It 'reports preserved dependency update configuration warnings through the envelope' {
        [System.IO.File]::WriteAllText((Join-Path $script:Repo 'renovate.json'), '{"extends":["config:recommended"]}')
        $result = Invoke-Alm4dCli -Arguments @('scaffold', 'web-resource', 'webresources/site/', '--kind', 'static', '--local', $script:Repo, '--output', 'json') -StateDir $script:State
        $result.ExitCode | Should -Be 0
        $result.Envelope.data.dependencyUpdateConfig.action | Should -Be 'Preserved'
        @($result.Envelope.warnings).Count | Should -Be 1
        $result.Envelope.warnings[0] | Should -Match 'Confirm it covers the new project'
        $result.Envelope.data.created | Should -Contain 'index.html'
    }

    It 'rejects change sets for scaffold commands' {
        $result = Invoke-Alm4dCli -Arguments @('scaffold', 'fabric', 'fabric/sales', '--change-set', 'demo', '--local', $script:Repo, '--output', 'json') -StateDir $script:State
        $result.ExitCode | Should -Be 2
        $result.Envelope.errors[0].code | Should -Be 'invalid_option'
        Test-Path -LiteralPath (Join-Path $script:Repo 'fabric/sales') | Should -BeFalse
    }

    It 'scaffolds a plug-in with the shared PAC CLI workflow' {
        InModuleScope $script:moduleName -Parameters @{ StateDir = $script:State; RepoPath = $script:Repo } {
            param($StateDir, $RepoPath)
            Mock Invoke-SetupScaffoldTool {
                $leaf = [string]$Arguments[[array]::IndexOf($Arguments, '-o') + 1]
                $project = Join-Path $WorkingDirectory $leaf
                New-Item -ItemType Directory -Path $project -Force | Out-Null
                [System.IO.File]::WriteAllText((Join-Path $project "$leaf.csproj"), '<Project Sdk="Microsoft.NET.Sdk"></Project>')
            }
            $result = Invoke-Alm4dCli -Arguments @('scaffold', 'plugin', 'plugins/Contoso.Plugins', '--kind', 'package', '--author', 'Contoso', '--skip-signing', 'on', '--local', $RepoPath, '--output', 'json') -StateDir $StateDir
            $result.ExitCode | Should -Be 0
            $result.Envelope.data.mapping.source | Should -Be 'plugins/Contoso.Plugins/bin/Release/Contoso.Plugins.1.0.0.nupkg'
            Should -Invoke Invoke-SetupScaffoldTool -Times 1 -Exactly -ParameterFilter { $FilePath -eq 'pac' -and $Arguments -contains '--skip-signing' -and $Arguments -contains 'Contoso' }
        }
    }

    It 'requires a local target before resolving a remote snapshot' {
        InModuleScope $script:moduleName -Parameters @{ StateDir = $script:State } {
            param($StateDir)
            Mock Resolve-Alm4dTarget { throw 'remote snapshot must not be resolved' }
            $result = Invoke-Alm4dCli -Arguments @('scaffold', 'fabric', 'fabric/sales', '--github', 'owner/repository', '--output', 'json') -StateDir $StateDir
            $result.ExitCode | Should -Be 2
            $result.Envelope.errors[0].code | Should -Be 'local_target_required'
            Should -Invoke Resolve-Alm4dTarget -Times 0 -Exactly
        }
    }
}
