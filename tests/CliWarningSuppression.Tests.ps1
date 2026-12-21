BeforeAll {
    $repoRoot = Split-Path $PSScriptRoot -Parent
    Import-Module (Join-Path $repoRoot 'cli/Alm4Dataverse.Cli.psd1') -Force
}

Describe 'alm4d warning commands' {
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
    solutions = @(@{ name = 'Contoso' })
}
'@ | Set-Content -LiteralPath (Join-Path $repo 'alm-config.psd1')
        & git -C $repo init --quiet | Out-Null
        & git -C $repo config user.name 'Fixture'
        & git -C $repo config user.email 'fixture@example.invalid'
        & git -C $repo add -- alm-config.psd1 | Out-Null
        & git -C $repo commit --quiet -m 'Initial configuration' | Out-Null
        $script:Repo = $repo
    }

    It 'lists, adds, updates, shows and removes scoped and global suppressions' {
        $empty = Invoke-Alm4dCli -Arguments @('warning', 'list', '--local', $script:Repo, '--output', 'json') -StateDir $script:State
        $empty.ExitCode | Should -Be 0
        $empty.Envelope.data.suppressions.Count | Should -Be 0

        $planned = Invoke-Alm4dCli -Arguments @('warning', 'add', 'ALM-001', '--scope', 'solutions/Contoso', '--reason', 'Owned by another repository.', '--local', $script:Repo, '--output', 'json') -StateDir $script:State
        $planned.ExitCode | Should -Be 6
        $planned.Envelope.errors[0].code | Should -Be 'confirmation_required'

        $added = Invoke-Alm4dCli -Arguments @('warning', 'add', 'ALM-001', '--scope', 'solutions/Contoso', '--reason', 'Owned by another repository.', '--local', $script:Repo, '--output', 'json', '--yes') -StateDir $script:State
        $added.ExitCode | Should -Be 0
        $configText = Get-Content -LiteralPath (Join-Path $script:Repo 'alm-config.psd1') -Raw
        $configText | Should -Match '# keep this comment'
        $config = Import-PowerShellDataFile -LiteralPath (Join-Path $script:Repo 'alm-config.psd1')
        $config.warningSuppressions.Count | Should -Be 1
        $config.warningSuppressions[0].id | Should -Be 'ALM-001'
        $config.warningSuppressions[0].scope | Should -Be 'solutions/Contoso'
        $config.warningSuppressions[0].reason | Should -Be 'Owned by another repository.'

        $global = Invoke-Alm4dCli -Arguments @('warning', 'add', '*', '--reason', 'Accepted repository-wide.', '--local', $script:Repo, '--output', 'json', '--yes') -StateDir $script:State
        $global.ExitCode | Should -Be 0

        $list = Invoke-Alm4dCli -Arguments @('warning', 'list', '--local', $script:Repo, '--output', 'json') -StateDir $script:State
        $list.ExitCode | Should -Be 0
        $list.Envelope.data.suppressions.Count | Should -Be 2
        @($list.Envelope.data.suppressions | Where-Object { $_.id -eq '*' -and $_.scope -eq 'global' }).Count | Should -Be 1

        $filtered = Invoke-Alm4dCli -Arguments @('warning', 'list', '--id', 'ALM-001', '--scope', 'solutions/Contoso', '--local', $script:Repo, '--output', 'json') -StateDir $script:State
        $filtered.ExitCode | Should -Be 0
        $filtered.Envelope.data.suppressions.Count | Should -Be 1

        $shown = Invoke-Alm4dCli -Arguments @('warning', 'show', 'ALM-001', '--local', $script:Repo, '--output', 'json') -StateDir $script:State
        $shown.ExitCode | Should -Be 0
        $shown.Envelope.data.id | Should -Be 'ALM-001'
        $shown.Envelope.data.suppressions.Count | Should -Be 1

        $updated = Invoke-Alm4dCli -Arguments @('warning', 'set', 'ALM-001', '--scope', 'solutions/Contoso', '--reason', 'Updated justification.', '--local', $script:Repo, '--output', 'json', '--yes') -StateDir $script:State
        $updated.ExitCode | Should -Be 0
        $configAfterUpdate = Import-PowerShellDataFile -LiteralPath (Join-Path $script:Repo 'alm-config.psd1')
        @($configAfterUpdate.warningSuppressions | Where-Object { $_.id -eq 'ALM-001' })[0].reason | Should -Be 'Updated justification.'

        $removedScoped = Invoke-Alm4dCli -Arguments @('warning', 'remove', 'ALM-001', '--scope', 'solutions/Contoso', '--local', $script:Repo, '--output', 'json', '--yes') -StateDir $script:State
        $removedScoped.ExitCode | Should -Be 0
        (Import-PowerShellDataFile -LiteralPath (Join-Path $script:Repo 'alm-config.psd1')).warningSuppressions.Count | Should -Be 1

        $removedAll = Invoke-Alm4dCli -Arguments @('warning', 'remove', '*', '--local', $script:Repo, '--output', 'json', '--yes') -StateDir $script:State
        $removedAll.ExitCode | Should -Be 0
        (Import-PowerShellDataFile -LiteralPath (Join-Path $script:Repo 'alm-config.psd1')).ContainsKey('warningSuppressions') | Should -BeFalse
    }

    It 'rejects invalid IDs, scopes, blank reasons and duplicate or missing entries' {
        $before = Get-Content -LiteralPath (Join-Path $script:Repo 'alm-config.psd1') -Raw

        $badId = Invoke-Alm4dCli -Arguments @('warning', 'add', 'ALM-999', '--reason', 'Reason.', '--local', $script:Repo, '--output', 'json', '--yes') -StateDir $script:State
        $badId.ExitCode | Should -Be 2
        $badId.Envelope.errors[0].code | Should -Be 'invalid_value'

        $badScope = Invoke-Alm4dCli -Arguments @('warning', 'add', 'ALM-001', '--scope', 'solutions/Contoso/Child', '--reason', 'Reason.', '--local', $script:Repo, '--output', 'json', '--yes') -StateDir $script:State
        $badScope.ExitCode | Should -Be 2
        $badScope.Envelope.errors[0].code | Should -Be 'invalid_value'

        $missingReason = Invoke-Alm4dCli -Arguments @('warning', 'add', 'ALM-001', '--local', $script:Repo, '--output', 'json', '--yes') -StateDir $script:State
        $missingReason.ExitCode | Should -Be 2
        $missingReason.Envelope.errors[0].code | Should -Be 'missing_option'

        $blankReason = Invoke-Alm4dCli -Arguments @('warning', 'add', 'ALM-001', '--reason', '   ', '--local', $script:Repo, '--output', 'json', '--yes') -StateDir $script:State
        $blankReason.ExitCode | Should -Be 2
        $blankReason.Envelope.errors[0].code | Should -Be 'invalid_value'

        $missing = Invoke-Alm4dCli -Arguments @('warning', 'remove', 'ALM-001', '--local', $script:Repo, '--output', 'json', '--yes') -StateDir $script:State
        $missing.ExitCode | Should -Be 4
        $missing.Envelope.errors[0].code | Should -Be 'warning_suppression_not_found'

        (Get-Content -LiteralPath (Join-Path $script:Repo 'alm-config.psd1') -Raw) | Should -Be $before

        $added = Invoke-Alm4dCli -Arguments @('warning', 'add', 'alm-001', '--reason', 'Reason.', '--local', $script:Repo, '--output', 'json', '--yes') -StateDir $script:State
        $added.ExitCode | Should -Be 0
        (Import-PowerShellDataFile -LiteralPath (Join-Path $script:Repo 'alm-config.psd1')).warningSuppressions[0].id | Should -Be 'ALM-001'

        $duplicate = Invoke-Alm4dCli -Arguments @('warning', 'add', 'ALM-001', '--reason', 'Again.', '--local', $script:Repo, '--output', 'json', '--yes') -StateDir $script:State
        $duplicate.ExitCode | Should -Be 4
        $duplicate.Envelope.errors[0].code | Should -Be 'warning_suppression_exists'

        $missingSet = Invoke-Alm4dCli -Arguments @('warning', 'set', 'ALM-001', '--scope', 'solutions/Contoso', '--reason', 'Again.', '--local', $script:Repo, '--output', 'json', '--yes') -StateDir $script:State
        $missingSet.ExitCode | Should -Be 4
        $missingSet.Envelope.errors[0].code | Should -Be 'warning_suppression_not_found'
    }

    It 'accepts static analysis warning IDs for suppression' {
        $added = Invoke-Alm4dCli -Arguments @('warning', 'add', 'alm-101', '--reason', 'Lint script is added by the application team.', '--local', $script:Repo, '--output', 'json', '--yes') -StateDir $script:State
        $added.ExitCode | Should -Be 0
        $config = Import-PowerShellDataFile -LiteralPath (Join-Path $script:Repo 'alm-config.psd1')
        $config.warningSuppressions[0].id | Should -Be 'ALM-101'
        $config.warningSuppressions[0].scope | Should -Be 'global'

        $shown = Invoke-Alm4dCli -Arguments @('warning', 'show', 'ALM-101', '--local', $script:Repo, '--output', 'json') -StateDir $script:State
        $shown.ExitCode | Should -Be 0
        $shown.Envelope.data.id | Should -Be 'ALM-101'
        $shown.Envelope.data.suppressions.Count | Should -Be 1
    }

    It 'validates the suppression shape and classifies ownership' {
        $configPath = Join-Path $script:Repo 'alm-config.psd1'
        $content = Get-Content -LiteralPath $configPath -Raw
        Set-Content -LiteralPath $configPath -Value ($content -replace '\}\s*$', "    warningSuppressions = 'invalid'`n}`n") -NoNewline
        $validate = Invoke-Alm4dCli -Arguments @('config', 'validate', '--local', $script:Repo, '--output', 'json') -StateDir $script:State
        $validate.ExitCode | Should -Be 0
        $validate.Envelope.data.valid | Should -BeFalse
        @($validate.Envelope.data.issues | Where-Object { $_.Path -eq 'warningSuppressions' -and $_.Severity -eq 'error' }).Count | Should -Be 1

        $ownership = Invoke-Alm4dCli -Arguments @('config', 'ownership', '--local', $script:Repo, '--output', 'json') -StateDir $script:State
        $ownership.ExitCode | Should -Be 0
        @($ownership.Envelope.data.records | Where-Object { $_.Path -eq 'warningSuppressions' -and $_.Status -eq 'Managed' }).Count | Should -Be 1

        Set-Content -LiteralPath $configPath -Value ($content -replace '\}\s*$', "    warningSuppressions = @(@{ id = 'ALM-999'; reason = 'Unknown.' }, @{ id = 'ALM-001'; reason = '   ' })`n}`n") -NoNewline
        $entryValidate = Invoke-Alm4dCli -Arguments @('config', 'validate', '--local', $script:Repo, '--output', 'json') -StateDir $script:State
        $entryValidate.ExitCode | Should -Be 0
        $entryValidate.Envelope.data.valid | Should -BeTrue
        @($entryValidate.Envelope.data.issues | Where-Object { $_.Path -like 'warningSuppressions*' -and $_.Severity -eq 'warning' }).Count | Should -Be 2

        Set-Content -LiteralPath $configPath -Value ($content -replace '\}\s*$', "    warningErrors = @('ALM-001', 'ALM-999')`n}`n") -NoNewline
        $errorValidate = Invoke-Alm4dCli -Arguments @('config', 'validate', '--local', $script:Repo, '--output', 'json') -StateDir $script:State
        $errorValidate.ExitCode | Should -Be 0
        @($errorValidate.Envelope.data.issues | Where-Object { $_.Path -like 'warningErrors*' -and $_.Severity -eq 'warning' }).Count | Should -Be 1
        @($errorValidate.Envelope.data.issues | Where-Object { $_.Path -like 'warningErrors*' -and $_.Message -match 'ALM-999' }).Count | Should -Be 1
    }

    It 'adds, lists and removes error-level warning rules' {
        $planned = Invoke-Alm4dCli -Arguments @('warning', 'error', 'add', 'ALM-001', '--local', $script:Repo, '--output', 'json') -StateDir $script:State
        $planned.ExitCode | Should -Be 6
        $added = Invoke-Alm4dCli -Arguments @('warning', 'error', 'add', 'alm-001', '--local', $script:Repo, '--output', 'json', '--yes') -StateDir $script:State
        $added.ExitCode | Should -Be 0
        $config = Import-PowerShellDataFile -LiteralPath (Join-Path $script:Repo 'alm-config.psd1')
        $config.warningErrors | Should -Be @('ALM-001')

        $listed = Invoke-Alm4dCli -Arguments @('warning', 'error', 'list', '--local', $script:Repo, '--output', 'json') -StateDir $script:State
        $listed.ExitCode | Should -Be 0
        $listed.Envelope.data.errors | Should -Be @('ALM-001')

        $duplicate = Invoke-Alm4dCli -Arguments @('warning', 'error', 'add', 'ALM-001', '--local', $script:Repo, '--output', 'json', '--yes') -StateDir $script:State
        $duplicate.ExitCode | Should -Be 4
        $duplicate.Envelope.errors[0].code | Should -Be 'warning_error_exists'

        $missing = Invoke-Alm4dCli -Arguments @('warning', 'error', 'remove', 'ALM-002', '--local', $script:Repo, '--output', 'json', '--yes') -StateDir $script:State
        $missing.ExitCode | Should -Be 4
        $missing.Envelope.errors[0].code | Should -Be 'warning_error_not_found'

        $removed = Invoke-Alm4dCli -Arguments @('warning', 'error', 'remove', 'ALM-001', '--local', $script:Repo, '--output', 'json', '--yes') -StateDir $script:State
        $removed.ExitCode | Should -Be 0
        (Import-PowerShellDataFile -LiteralPath (Join-Path $script:Repo 'alm-config.psd1')).ContainsKey('warningErrors') | Should -BeFalse

        $badId = Invoke-Alm4dCli -Arguments @('warning', 'error', 'add', 'ALM-999', '--local', $script:Repo, '--output', 'json', '--yes') -StateDir $script:State
        $badId.ExitCode | Should -Be 2
        $badId.Envelope.errors[0].code | Should -Be 'invalid_value'
    }

    It 'exposes commands, options and capability in schema and help' {
        $schema = Invoke-Alm4dCli -Arguments @('schema', '--output', 'json') -StateDir $script:State
        $schema.ExitCode | Should -Be 0
        foreach ($commandName in @('warning add', 'warning list', 'warning remove', 'warning set', 'warning show', 'warning error add', 'warning error list', 'warning error remove')) {
            $command = @($schema.Envelope.data.commands | Where-Object { $_.command -eq $commandName })
            $command.Count | Should -Be 1
            $command[0].capability | Should -Be 'configuration-warnings'
        }
        $addCommand = @($schema.Envelope.data.commands | Where-Object { $_.command -eq 'warning add' })[0]
        $addCommand.options.scope | Should -Be 'String'
        $addCommand.options.reason | Should -Be 'String'
        $listCommand = @($schema.Envelope.data.commands | Where-Object { $_.command -eq 'warning list' })[0]
        $listCommand.options.id | Should -Be 'String'
        $listCommand.options.scope | Should -Be 'String'

        $help = Invoke-Alm4dCli -Arguments @('help', 'warning') -StateDir $script:State
        $help.ExitCode | Should -Be 0
        $text = $help.Output -join "`n"
        $text | Should -Match 'warning add'
        $text | Should -Match 'warning remove'
        $text | Should -Match 'warning set'
    }

    It 'blocks warning commands on versions without the capability' {
        $configPath = Join-Path $script:Repo 'alm-config.psd1'
        $content = Get-Content -LiteralPath $configPath -Raw
        Set-Content -LiteralPath $configPath -Value ($content -replace "ref = 'main'", "ref = 'v1.37.1'") -NoNewline
        $blockedList = Invoke-Alm4dCli -Arguments @('warning', 'list', '--local', $script:Repo, '--output', 'json') -StateDir $script:State
        $blockedList.ExitCode | Should -Be 4
        $blockedList.Envelope.errors[0].code | Should -Be 'feature_unsupported'
        $blockedAdd = Invoke-Alm4dCli -Arguments @('warning', 'add', 'ALM-001', '--reason', 'Reason.', '--local', $script:Repo, '--output', 'json', '--yes') -StateDir $script:State
        $blockedAdd.ExitCode | Should -Be 4
        $blockedAdd.Envelope.errors[0].code | Should -Be 'feature_unsupported'
    }
}
