BeforeAll {
    $repoRoot = Split-Path $PSScriptRoot -Parent
    Import-Module (Join-Path $repoRoot 'cli/Alm4Dataverse.Cli.psd1') -Force
}

Describe 'alm4d static analysis commands' {
    BeforeEach {
        $script:State = Join-Path $TestDrive ("state-" + [guid]::NewGuid().ToString('n'))
        $repo = Join-Path $TestDrive ("app-" + [guid]::NewGuid().ToString('n'))
        New-Item -ItemType Directory -Path $repo -Force | Out-Null
        @'
@{
    # keep this comment
    provider = 'GitHub'
    repository = 'acme/shared'
    ref = 'main'
    branches = @{}
    solutions = @()
}
'@ | Set-Content -LiteralPath (Join-Path $repo 'alm-config.psd1')
        & git -C $repo init --quiet | Out-Null
        & git -C $repo config user.name 'Fixture'
        & git -C $repo config user.email 'fixture@example.invalid'
        & git -C $repo add -- alm-config.psd1 | Out-Null
        & git -C $repo commit --quiet -m 'Initial configuration' | Out-Null
        $script:Repo = $repo
    }

    It 'shows effective defaults and updates npm, dotnet and exclusion settings through a reviewed plan' {
        $show = Invoke-Alm4dCli -Arguments @('static-analysis', 'show', '--local', $script:Repo, '--output', 'json') -StateDir $script:State
        $show.ExitCode | Should -Be 0
        $show.Envelope.data.summary | Should -Match 'npm checks on; .NET checks on; 0 excluded'
        $show.Envelope.data.ecosystems.npm.requiredPackages | Should -Be @('@alm4dataverse/dataverse-analyzers', 'eslint', 'typescript')
        $show.Envelope.data.ecosystems.npm.presetImport | Should -Be '@alm4dataverse/dataverse-analyzers'
        $show.Envelope.data.ecosystems.npm.Contains('presetFiles') | Should -BeFalse
        $show.Envelope.data.ecosystems.dotnet.projectFilePattern | Should -Be '*.csproj'
        $show.Envelope.data.ecosystems.dotnet.requiredAnalyzerPackages | Should -Be @('ALM4Dataverse.DataverseAnalyzers')

        $planned = Invoke-Alm4dCli -Arguments @('static-analysis', 'set', '--npm', 'off', '--exclude', 'legacy/*', '--local', $script:Repo, '--output', 'json') -StateDir $script:State
        $planned.ExitCode | Should -Be 6
        $planned.Envelope.errors[0].code | Should -Be 'confirmation_required'

        $applied = Invoke-Alm4dCli -Arguments @('static-analysis', 'set', '--npm', 'off', '--exclude', 'legacy/*', '--dotnet', 'off', '--local', $script:Repo, '--output', 'json', '--yes') -StateDir $script:State
        $applied.ExitCode | Should -Be 0
        $configText = Get-Content -LiteralPath (Join-Path $script:Repo 'alm-config.psd1') -Raw
        $configText | Should -Match '# keep this comment'
        $config = Import-PowerShellDataFile -LiteralPath (Join-Path $script:Repo 'alm-config.psd1')
        $config.staticAnalysis.exclude | Should -Be @('legacy/*')
        $config.staticAnalysis.ecosystems.npm.enabled | Should -BeFalse
        $config.staticAnalysis.ecosystems.dotnet.enabled | Should -BeFalse

        $showAfter = Invoke-Alm4dCli -Arguments @('static-analysis', 'show', '--local', $script:Repo, '--output', 'json') -StateDir $script:State
        $showAfter.ExitCode | Should -Be 0
        $showAfter.Envelope.data.ecosystems.npm.enabled | Should -BeFalse
        $showAfter.Envelope.data.exclude | Should -Be @('legacy/*')

        $cleared = Invoke-Alm4dCli -Arguments @('static-analysis', 'set', '--clear-exclude', '--dotnet', 'on', '--local', $script:Repo, '--output', 'json', '--yes') -StateDir $script:State
        $cleared.ExitCode | Should -Be 0
        $configAfterClear = Import-PowerShellDataFile -LiteralPath (Join-Path $script:Repo 'alm-config.psd1')
        $configAfterClear.staticAnalysis.ecosystems.dotnet.enabled | Should -BeTrue
        $configAfterClear.staticAnalysis.ContainsKey('exclude') | Should -BeFalse

        $reset = Invoke-Alm4dCli -Arguments @('static-analysis', 'set', '--reset', '--local', $script:Repo, '--output', 'json', '--yes') -StateDir $script:State
        $reset.ExitCode | Should -Be 0
        (Import-PowerShellDataFile -LiteralPath (Join-Path $script:Repo 'alm-config.psd1')).ContainsKey('staticAnalysis') | Should -BeFalse
    }

    It 'exposes commands and options in schema and help' {
        $schema = Invoke-Alm4dCli -Arguments @('schema', '--output', 'json') -StateDir $script:State
        $schema.ExitCode | Should -Be 0
        $setCommand = @($schema.Envelope.data.commands | Where-Object { $_.command -eq 'static-analysis set' })[0]
        $setCommand | Should -Not -BeNullOrEmpty
        $setCommand.capability | Should -Be 'static-analysis'
        $setCommand.options.npm | Should -Be 'Bool'
        $setCommand.options.dotnet | Should -Be 'Bool'
        $setCommand.options.exclude | Should -Be 'StringArray'
        $setCommand.options.reset | Should -Be 'Switch'
        @($schema.Envelope.data.commands | Where-Object { $_.command -eq 'static-analysis show' }).Count | Should -Be 1

        $help = Invoke-Alm4dCli -Arguments @('help', 'static-analysis') -StateDir $script:State
        $help.ExitCode | Should -Be 0
        $text = $help.Output -join "`n"
        $text | Should -Match 'static-analysis show'
        $text | Should -Match 'static-analysis set'
    }

    It 'rejects missing or invalid options without changing configuration' {
        $before = Get-Content -LiteralPath (Join-Path $script:Repo 'alm-config.psd1') -Raw
        $missing = Invoke-Alm4dCli -Arguments @('static-analysis', 'set', '--local', $script:Repo, '--output', 'json', '--yes') -StateDir $script:State
        $missing.ExitCode | Should -Be 2
        $missing.Envelope.errors[0].code | Should -Be 'missing_option'

        $invalid = Invoke-Alm4dCli -Arguments @('static-analysis', 'set', '--npm=maybe', '--local', $script:Repo, '--output', 'json', '--yes') -StateDir $script:State
        $invalid.ExitCode | Should -Be 2
        $invalid.Envelope.errors[0].code | Should -Be 'invalid_boolean'
        (Get-Content -LiteralPath (Join-Path $script:Repo 'alm-config.psd1') -Raw) | Should -Be $before
    }

    It 'validates hand-edited static analysis settings' {
        $configPath = Join-Path $script:Repo 'alm-config.psd1'
        $configText = Get-Content -LiteralPath $configPath -Raw
        Set-Content -LiteralPath $configPath -Value ($configText -replace '\}\s*$', "    staticAnalysis = 'invalid'`n}") -NoNewline
        $validate = Invoke-Alm4dCli -Arguments @('config', 'validate', '--local', $script:Repo, '--output', 'json') -StateDir $script:State
        $validate.ExitCode | Should -Be 0
        $validate.Envelope.data.valid | Should -BeFalse
        @($validate.Envelope.data.issues | Where-Object { $_.Path -eq 'staticAnalysis' -and $_.Severity -eq 'error' }).Count | Should -Be 1

        $show = Invoke-Alm4dCli -Arguments @('static-analysis', 'show', '--local', $script:Repo, '--output', 'json') -StateDir $script:State
        $show.ExitCode | Should -Be 2
        $show.Envelope.errors[0].code | Should -Be 'invalid_value'

        $configText = Get-Content -LiteralPath $configPath -Raw
        Set-Content -LiteralPath $configPath -Value ($configText -replace "staticAnalysis = 'invalid'", "staticAnalysis = @{ ecosystems = @{ npm = @{ enabled = 'maybe' } } }") -NoNewline
        $nestedValidate = Invoke-Alm4dCli -Arguments @('config', 'validate', '--local', $script:Repo, '--output', 'json') -StateDir $script:State
        $nestedValidate.ExitCode | Should -Be 0
        $nestedValidate.Envelope.data.valid | Should -BeFalse
        @($nestedValidate.Envelope.data.issues | Where-Object { $_.Path -like 'staticAnalysis*' -and $_.Severity -eq 'error' }).Count | Should -BeGreaterThan 0
        $nestedShow = Invoke-Alm4dCli -Arguments @('static-analysis', 'show', '--local', $script:Repo, '--output', 'json') -StateDir $script:State
        $nestedShow.ExitCode | Should -Be 2
        $nestedShow.Envelope.errors[0].code | Should -Be 'invalid_value'
    }

    It 'blocks static analysis commands on versions that do not support the capability' {
        $configPath = Join-Path $script:Repo 'alm-config.psd1'
        $content = Get-Content -LiteralPath $configPath -Raw
        Set-Content -LiteralPath $configPath -Value ($content -replace "ref = 'main'", "ref = 'v1.37.1'") -NoNewline
        $blockedShow = Invoke-Alm4dCli -Arguments @('static-analysis', 'show', '--local', $script:Repo, '--output', 'json') -StateDir $script:State
        $blockedShow.ExitCode | Should -Be 4
        $blockedShow.Envelope.errors[0].code | Should -Be 'feature_unsupported'
        $blockedSet = Invoke-Alm4dCli -Arguments @('static-analysis', 'set', '--npm', 'off', '--local', $script:Repo, '--output', 'json', '--yes') -StateDir $script:State
        $blockedSet.ExitCode | Should -Be 4
        $blockedSet.Envelope.errors[0].code | Should -Be 'feature_unsupported'
    }
}
