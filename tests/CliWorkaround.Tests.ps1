BeforeAll {
    $repoRoot = Split-Path $PSScriptRoot -Parent
    Import-Module (Join-Path $repoRoot 'cli/Alm4Dataverse.Cli.psd1') -Force
}

Describe 'alm4d workaround commands' {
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

    It 'shows the default and updates the workaround setting through a reviewed plan' {
        $show = Invoke-Alm4dCli -Arguments @('workaround', 'show', '--local', $script:Repo, '--output', 'json') -StateDir $script:State
        $show.ExitCode | Should -Be 0
        $show.Envelope.data.workarounds.agentFileAttachmentPaths | Should -BeTrue

        $set = Invoke-Alm4dCli -Arguments @('workaround', 'set', '--agent-file-attachment-paths', 'off', '--local', $script:Repo, '--output', 'json') -StateDir $script:State
        $set.ExitCode | Should -Be 6
        $set.Envelope.errors[0].code | Should -Be 'confirmation_required'

        $applied = Invoke-Alm4dCli -Arguments @('workaround', 'set', '--agent-file-attachment-paths', 'off', '--local', $script:Repo, '--output', 'json', '--yes') -StateDir $script:State
        $applied.ExitCode | Should -Be 0
        $configText = Get-Content -LiteralPath (Join-Path $script:Repo 'alm-config.psd1') -Raw
        $configText | Should -Match '# keep this comment'
        (Import-PowerShellDataFile -LiteralPath (Join-Path $script:Repo 'alm-config.psd1')).workarounds.agentFileAttachmentPaths | Should -BeFalse

        $showAfter = Invoke-Alm4dCli -Arguments @('workaround', 'show', '--local', $script:Repo, '--output', 'json') -StateDir $script:State
        $showAfter.ExitCode | Should -Be 0
        $showAfter.Envelope.data.workarounds.agentFileAttachmentPaths | Should -BeFalse

        $on = Invoke-Alm4dCli -Arguments @('workaround', 'set', '--agent-file-attachment-paths', 'on', '--local', $script:Repo, '--output', 'json', '--yes') -StateDir $script:State
        $on.ExitCode | Should -Be 0
        (Import-PowerShellDataFile -LiteralPath (Join-Path $script:Repo 'alm-config.psd1')).workarounds.agentFileAttachmentPaths | Should -BeTrue
    }

    It 'exposes the commands and option in schema and help' {
        $schema = Invoke-Alm4dCli -Arguments @('schema', '--output', 'json') -StateDir $script:State
        $schema.ExitCode | Should -Be 0
        $command = @($schema.Envelope.data.commands | Where-Object { $_.command -eq 'workaround set' })[0]
        $command | Should -Not -BeNullOrEmpty
        $command.capability | Should -Be 'workarounds'
        $command.options.'agent-file-attachment-paths' | Should -Be 'Bool'

        $help = Invoke-Alm4dCli -Arguments @('help', 'workaround') -StateDir $script:State
        $help.ExitCode | Should -Be 0
        $text = $help.Output -join "`n"
        $text | Should -Match 'workaround show'
        $text | Should -Match 'workaround set'
    }

    It 'rejects missing and invalid option values without changing configuration' {
        $before = Get-Content -LiteralPath (Join-Path $script:Repo 'alm-config.psd1') -Raw
        $missing = Invoke-Alm4dCli -Arguments @('workaround', 'set', '--local', $script:Repo, '--output', 'json', '--yes') -StateDir $script:State
        $missing.ExitCode | Should -Be 2
        $missing.Envelope.errors[0].code | Should -Be 'missing_option'

        $invalid = Invoke-Alm4dCli -Arguments @('workaround', 'set', '--agent-file-attachment-paths=maybe', '--local', $script:Repo, '--output', 'json', '--yes') -StateDir $script:State
        $invalid.ExitCode | Should -Be 2
        $invalid.Envelope.errors[0].code | Should -Be 'invalid_boolean'
        (Get-Content -LiteralPath (Join-Path $script:Repo 'alm-config.psd1') -Raw) | Should -Be $before
    }

    It 'validates hand-edited workaround settings' {
        $configPath = Join-Path $script:Repo 'alm-config.psd1'
        $configText = Get-Content -LiteralPath $configPath -Raw
        Set-Content -LiteralPath $configPath -Value ($configText -replace '\}\s*$', "    workarounds = 'invalid'`n}") -NoNewline
        $validate = Invoke-Alm4dCli -Arguments @('config', 'validate', '--local', $script:Repo, '--output', 'json') -StateDir $script:State
        $validate.ExitCode | Should -Be 0
        $validate.Envelope.data.valid | Should -BeFalse
        @($validate.Envelope.data.issues | Where-Object { $_.Path -eq 'workarounds' -and $_.Severity -eq 'error' }).Count | Should -Be 1

        $show = Invoke-Alm4dCli -Arguments @('workaround', 'show', '--local', $script:Repo, '--output', 'json') -StateDir $script:State
        $show.ExitCode | Should -Be 2
        $show.Envelope.errors[0].code | Should -Be 'invalid_value'

        Set-Content -LiteralPath $configPath -Value ($configText -replace '\}\s*$', "    workarounds = @{ agentFileAttachmentPaths = 'false' }`n}") -NoNewline
        $validateType = Invoke-Alm4dCli -Arguments @('config', 'validate', '--local', $script:Repo, '--output', 'json') -StateDir $script:State
        $validateType.ExitCode | Should -Be 0
        $validateType.Envelope.data.valid | Should -BeFalse
        @($validateType.Envelope.data.issues | Where-Object { $_.Path -eq 'workarounds.agentFileAttachmentPaths' }).Count | Should -Be 1
    }

    It 'blocks workaround commands on versions that do not support the capability' {
        $configPath = Join-Path $script:Repo 'alm-config.psd1'
        $content = Get-Content -LiteralPath $configPath -Raw
        Set-Content -LiteralPath $configPath -Value ($content -replace "ref = 'main'", "ref = 'v1.37.1'") -NoNewline
        $blockedShow = Invoke-Alm4dCli -Arguments @('workaround', 'show', '--local', $script:Repo, '--output', 'json') -StateDir $script:State
        $blockedShow.ExitCode | Should -Be 4
        $blockedShow.Envelope.errors[0].code | Should -Be 'feature_unsupported'
        $blockedSet = Invoke-Alm4dCli -Arguments @('workaround', 'set', '--agent-file-attachment-paths', 'off', '--local', $script:Repo, '--output', 'json', '--yes') -StateDir $script:State
        $blockedSet.ExitCode | Should -Be 4
        $blockedSet.Envelope.errors[0].code | Should -Be 'feature_unsupported'
    }
}
