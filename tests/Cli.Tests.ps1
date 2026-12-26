[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Test fixtures create isolated temporary files under Pester TestDrive.')]
param()

BeforeAll {
    $script:repoRoot = Split-Path $PSScriptRoot -Parent
    Import-Module (Join-Path $script:repoRoot 'cli/Alm4Dataverse.Cli.psd1') -Force
    $script:moduleName = 'Alm4Dataverse.Cli'

    function New-CliTestRepository {
        param([string]$Provider = 'GitHub', [string]$Extra = '')
        $path = Join-Path $TestDrive ("app-" + [guid]::NewGuid().ToString('n'))
        $null = New-Item -ItemType Directory -Path $path -Force
        $config = @"
@{
    # preserve this comment
    provider = '$Provider'
    repository = 'acme/shared'
    ref = 'main'
    branches = @{}
    solutions = @()
    customKept = 'yes'
$Extra
}
"@
        if ($Extra -match 'branches\s*=') { $config = $config -replace '(?m)^\s*branches = @\{\}\r?\n', '' }
        if ($Extra -match 'solutions\s*=') { $config = $config -replace '(?m)^\s*solutions = @\(\)\r?\n', '' }
        [System.IO.File]::WriteAllText((Join-Path $path 'alm-config.psd1'), $config)
        & git -C $path init --quiet | Out-Null
        & git -C $path config user.name 'Fixture'
        & git -C $path config user.email 'fixture@example.invalid'
        & git -C $path add -- alm-config.psd1 | Out-Null
        & git -C $path commit --quiet -m 'Initial configuration' | Out-Null
        return $path
    }

    function Invoke-CliTest {
        param(
            [Parameter(Mandatory)][AllowEmptyCollection()][string[]]$Arguments,
            [string]$StateDir = $script:State,
            [string]$TargetPath = '',
            [switch]$NoTarget
        )
        $all = @($Arguments)
        if (-not $NoTarget -and $TargetPath) { $all += @('--local', $TargetPath) }
        $all += @('--output', 'json')
        $result = Invoke-Alm4dCli -Arguments $all -StateDir $StateDir
        $envelope = $result.Envelope
        if ($envelope -is [hashtable]) { $envelope = [pscustomobject]$envelope }
        return [pscustomobject]@{ ExitCode = $result.ExitCode; Output = $result.Output; Envelope = $envelope; Data = $envelope.data }
    }
}

Describe 'alm4d CLI foundation' {
    BeforeEach {
        $script:State = Join-Path $TestDrive ("state-" + [guid]::NewGuid().ToString('n'))
    }

    It 'reports version and a machine-readable command catalog' {
        $version = Invoke-CliTest -Arguments @('version') -NoTarget
        $version.ExitCode | Should -Be 0
        $version.Data.cli | Should -Be '1.0.0'
        $version.Data.sharedTemplateVersion | Should -Not -BeNullOrEmpty

        $schema = Invoke-CliTest -Arguments @('schema') -NoTarget
        $schema.ExitCode | Should -Be 0
        $commands = @($schema.Data.commands)
        $commands.Count | Should -BeGreaterThan 80
        @($commands | Where-Object { $_.command -eq 'solution mapping add' }).Count | Should -Be 1
        @($commands | Where-Object { $_.command -eq 'infrastructure-module add' }).Count | Should -Be 1
        @($commands | Where-Object { $_.command -eq 'dashboard' }).Count | Should -Be 1
        @($commands | Where-Object { $_.command -eq 'setup' }).Count | Should -Be 1
        @($commands | Where-Object { $_.command -eq 'apply' })[0].mutating | Should -BeTrue
        $tuningSet = @($commands | Where-Object { $_.command -eq 'tuning set' })[0]
        $tuningSet.options.Contains('use-package-deployer') | Should -BeTrue
    }

    It 'runs commands through the PowerShell launcher' {
        $launcher = Join-Path $script:repoRoot 'cli/bin/alm4d.ps1'
        $env:ALM4D_LAUNCHER_NO_EXIT = '1'
        try {
            $versionOutput = @(& $launcher version --state-dir $script:State)
            $versionOutput[-1] | Should -Be 0
            $versionOutput[0] | Should -Match 'alm4d 1\.0\.0'
            $bad = @(& $launcher frobnicate --state-dir $script:State)
            $bad[-1] | Should -Be 2
        }
        finally {
            Remove-Item Env:\ALM4D_LAUNCHER_NO_EXIT -ErrorAction SilentlyContinue
        }
    }

    It 'prints obvious default help with no arguments and full help for help' {
        $default = Invoke-Alm4dCli -Arguments @() -StateDir $script:State
        $default.ExitCode | Should -Be 0
        $default.Envelope.command | Should -Be 'default-help'
        $text = $default.Output -join "`n"
        $text | Should -Match 'Start guided setup:'
        $text | Should -Match 'alm4d setup'
        $text | Should -Match 'alm4d dashboard'
        $text | Should -Match "Run 'alm4d help' for the full command list"

        $help = Invoke-Alm4dCli -Arguments @('help') -StateDir $script:State
        $help.ExitCode | Should -Be 0
        $help.Envelope.command | Should -Be 'help'
        $helpText = $help.Output -join "`n"
        $helpText | Should -Match '(?m)^Groups:'
        $helpText | Should -Match '(?m)^  setup\s+Open guided setup'
        $helpText | Should -Match 'Global options:'
    }

    It 'prints group and command help' {
        $group = Invoke-CliTest -Arguments @('help', 'solution') -NoTarget
        $group.ExitCode | Should -Be 0
        ($group.Output -join "`n") | Should -Match 'solution mapping add'

        $command = Invoke-CliTest -Arguments @('help', 'environment', 'add') -NoTarget
        $command.ExitCode | Should -Be 0
        ($command.Output -join "`n") | Should -Match '--branch'
    }

    It 'rejects unknown commands and options with structured errors' {
        $unknown = Invoke-CliTest -Arguments @('frobnicate') -NoTarget
        $unknown.ExitCode | Should -Be 2
        $unknown.Envelope.errors[0].code | Should -Be 'unknown_command'

        $repo = New-CliTestRepository
        $badOption = Invoke-CliTest -Arguments @('branch', 'list', '--not-a-real-option') -TargetPath $repo
        $badOption.ExitCode | Should -Be 2
        $badOption.Envelope.errors[0].code | Should -Be 'unknown_option'
    }

    It 'requires an explicit target for repository commands' {
        $result = Invoke-CliTest -Arguments @('branch', 'list') -NoTarget
        $result.ExitCode | Should -Be 2
        $result.Envelope.errors[0].code | Should -Be 'target_required'
    }

    It 'saves and resolves named contexts' {
        $repo = New-CliTestRepository
        $use = Invoke-CliTest -Arguments @('context', 'use', 'local-dev', '--local', $repo) -NoTarget
        $use.ExitCode | Should -Be 0
        $list = Invoke-CliTest -Arguments @('context', 'list') -NoTarget
        @($list.Data.contexts.Keys) | Should -Contain 'local-dev'
        $show = Invoke-CliTest -Arguments @('branch', 'list', '--context', 'local-dev') -NoTarget
        $show.ExitCode | Should -Be 0
        $remove = Invoke-CliTest -Arguments @('context', 'remove', 'local-dev') -NoTarget
        $remove.ExitCode | Should -Be 0
        $missing = Invoke-CliTest -Arguments @('context', 'show', 'local-dev') -NoTarget
        $missing.ExitCode | Should -Be 4
    }
}

Describe 'alm4d configuration workflow' {
    BeforeEach {
        $script:State = Join-Path $TestDrive ("state-" + [guid]::NewGuid().ToString('n'))
        $script:Repo = New-CliTestRepository
    }

    It 'validates static analysis configuration against shared defaults and reports managed ownership' {
        $configPath = Join-Path $script:Repo 'alm-config.psd1'
        $content = Get-Content -LiteralPath $configPath -Raw
        $partial = $content -replace '\}\s*$', "    staticAnalysis = @{ exclude = @('legacy/*'); ecosystems = @{ npm = @{ enabled = `$false } } }`n}`n"
        Set-Content -LiteralPath $configPath -Value $partial -NoNewline

        $valid = Invoke-CliTest -Arguments @('config', 'validate') -TargetPath $script:Repo
        $valid.ExitCode | Should -Be 0
        $valid.Data.valid | Should -BeTrue

        $ownership = Invoke-CliTest -Arguments @('config', 'ownership', 'staticAnalysis') -TargetPath $script:Repo
        $ownership.ExitCode | Should -Be 0
        $record = @($ownership.Data.records | Where-Object { $_.Path -eq 'staticAnalysis' })
        $record.Count | Should -Be 1
        $record[0].Status | Should -Be 'Managed'
        $record[0].Description | Should -Match 'Guided setup edits static analysis checks'

        $explain = Invoke-CliTest -Arguments @('config', 'explain', 'staticAnalysis') -TargetPath $script:Repo
        $explain.ExitCode | Should -Be 0
        $explain.Data.ownership | Should -Be 'Managed'
        $explain.Data.value.exclude | Should -Be @('legacy/*')

        $invalid = $content -replace '\}\s*$', "    staticAnalysis = @{ exclude = @{ key = 'value' } }`n}`n"
        Set-Content -LiteralPath $configPath -Value $invalid -NoNewline
        $rejected = Invoke-CliTest -Arguments @('config', 'validate') -TargetPath $script:Repo
        $rejected.ExitCode | Should -Be 0
        $rejected.Data.valid | Should -BeFalse
        @($rejected.Data.issues | Where-Object { $_.Path -eq 'staticAnalysis' -and $_.Severity -eq 'error' }).Count | Should -Be 1

        $oldRef = $content -replace "ref = 'main'", "ref = 'v1.37.1'"
        Set-Content -LiteralPath $configPath -Value ($oldRef -replace '\}\s*$', "    staticAnalysis = @{ exclude = @('legacy/*') }`n}`n") -NoNewline
        $olderProfile = Invoke-CliTest -Arguments @('config', 'validate') -TargetPath $script:Repo
        $olderProfile.ExitCode | Should -Be 0
        $olderProfile.Data.valid | Should -BeFalse
        @($olderProfile.Data.issues | Where-Object { $_.Path -eq 'staticAnalysis' }).Count | Should -Be 1
    }

    It 'stages, plans and applies a combined branch and solution change set without touching comments' {
        $before = Get-Content -LiteralPath (Join-Path $script:Repo 'alm-config.psd1') -Raw
        $stage = Invoke-CliTest -Arguments @('branch', 'add', 'main', '--dev', 'Dev-main', '--change-set', 'main-setup') -TargetPath $script:Repo
        $stage.ExitCode | Should -Be 0
        $stage.Data.kind | Should -Be 'Configuration'
        $stage.Data.status | Should -Be 'staged'
        (Get-Content -LiteralPath (Join-Path $script:Repo 'alm-config.psd1') -Raw) | Should -BeExactly $before

        $addSolution = Invoke-CliTest -Arguments @('solution', 'add', 'ContosoCore', '--change-set', 'main-setup') -TargetPath $script:Repo
        $addSolution.ExitCode | Should -Be 0
        $mapping = Invoke-CliTest -Arguments @('solution', 'mapping', 'add', 'ContosoCore', '--type', 'Folder', '--source', 'webresources', '--destination', 'WebResources', '--change-set', 'main-setup') -TargetPath $script:Repo
        $mapping.ExitCode | Should -Be 0
        $setting = Invoke-CliTest -Arguments @('setting', 'set', 'AutoSave', '--phase', 'organization', '--value', '$true', '--change-set', 'main-setup') -TargetPath $script:Repo
        $setting.ExitCode | Should -Be 0

        $plan = Invoke-CliTest -Arguments @('change-set', 'plan', 'main-setup') -TargetPath $script:Repo
        $plan.ExitCode | Should -Be 0
        $plan.Data.status | Should -Be 'ready'
        $plan.Data.changeSetId | Should -Be 'main-setup'
        $plan.Data.actions[0].type | Should -Be 'file.write'
        $plan.Data.files[0].path | Should -Be 'alm-config.psd1'

        $diff = Invoke-CliTest -Arguments @('plan', 'diff', $plan.Data.planId) -NoTarget
        $diff.ExitCode | Should -Be 0
        ($diff.Output -join "`n") | Should -Match 'ContosoCore'

        $apply = Invoke-CliTest -Arguments @('apply', $plan.Data.planId, '--yes') -NoTarget
        $apply.ExitCode | Should -Be 0
        $apply.Envelope.status | Should -Be 'succeeded'
        $text = Get-Content -LiteralPath (Join-Path $script:Repo 'alm-config.psd1') -Raw
        $text | Should -Match 'preserve this comment'
        $text | Should -Match "customKept = 'yes'"
        $config = Import-PowerShellDataFile -LiteralPath (Join-Path $script:Repo 'alm-config.psd1')
        $config.branches.main.developmentEnvironment | Should -Be 'Dev-main'
        $config.solutions[0].name | Should -Be 'ContosoCore'
        $config.solutions[0].mappings[0].type | Should -Be 'Folder'
        $config.organizationSettings.AutoSave | Should -BeTrue

        $again = Invoke-CliTest -Arguments @('apply', $plan.Data.planId, '--yes') -NoTarget
        $again.ExitCode | Should -Be 0
        $again.Envelope.status | Should -Be 'already_applied'
        $closed = Invoke-CliTest -Arguments @('branch', 'set', 'main', '--dev', 'Other', '--change-set', 'main-setup') -TargetPath $script:Repo
        $closed.ExitCode | Should -Be 4
        $closed.Envelope.errors[0].code | Should -Be 'changeset_closed'
    }

    It 'applies a single mutation immediately after confirmation' {
        $repo = New-CliTestRepository
        $denied = Invoke-CliTest -Arguments @('branch', 'add', 'main', '--dev', 'Dev-main') -TargetPath $repo
        $denied.ExitCode | Should -Be 6
        $denied.Envelope.errors[0].code | Should -Be 'confirmation_required'
        (Import-PowerShellDataFile -LiteralPath (Join-Path $repo 'alm-config.psd1')).branches.Count | Should -Be 0

        $single = Invoke-CliTest -Arguments @('branch', 'add', 'main', '--dev', 'Dev-main', '--yes') -TargetPath $repo
        $single.ExitCode | Should -Be 0
        $single.Envelope.status | Should -Be 'succeeded'
        $single.Data.planId | Should -Not -BeNullOrEmpty
        $single.Data.applyId | Should -Not -BeNullOrEmpty
        $single.Data.status | Should -Be 'succeeded'
        $config = Import-PowerShellDataFile -LiteralPath (Join-Path $repo 'alm-config.psd1')
        $config.branches.main.developmentEnvironment | Should -Be 'Dev-main'
    }

    It 'plans and applies a named multi-step change set through the change-set group' {
        $stage = Invoke-CliTest -Arguments @('branch', 'add', 'main', '--dev', 'Dev-main', '--change-set', 'combined') -TargetPath $script:Repo
        $stage.ExitCode | Should -Be 0
        $stage.Data.status | Should -Be 'staged'
        $solution = Invoke-CliTest -Arguments @('solution', 'add', 'ContosoCore', '--change-set', 'combined') -TargetPath $script:Repo
        $solution.ExitCode | Should -Be 0
        (Get-Content -LiteralPath (Join-Path $script:Repo 'alm-config.psd1') -Raw) | Should -Match 'solutions = @\(\)'

        $missing = Invoke-CliTest -Arguments @('plan') -NoTarget
        $missing.ExitCode | Should -Be 2
        $missing.Envelope.errors[0].code | Should -Be 'unknown_command'

        $plan = Invoke-CliTest -Arguments @('change-set', 'plan', 'combined') -TargetPath $script:Repo
        $plan.ExitCode | Should -Be 0
        $plan.Data.status | Should -Be 'ready'
        $plan.Data.planId | Should -Not -BeNullOrEmpty
        $again = Invoke-CliTest -Arguments @('change-set', 'plan', 'combined') -TargetPath $script:Repo
        $again.Data.planId | Should -Be $plan.Data.planId

        $noYes = Invoke-CliTest -Arguments @('change-set', 'apply', 'combined') -TargetPath $script:Repo
        $noYes.ExitCode | Should -Be 6
        (Import-PowerShellDataFile -LiteralPath (Join-Path $script:Repo 'alm-config.psd1')).solutions.Count | Should -Be 0

        $applied = Invoke-CliTest -Arguments @('change-set', 'apply', 'combined', '--yes') -TargetPath $script:Repo
        $applied.ExitCode | Should -Be 0
        $applied.Envelope.status | Should -Be 'succeeded'
        $applied.Data.changeSetId | Should -Be 'combined'
        $applied.Data.planId | Should -Be $plan.Data.planId
        $applied.Data.applyId | Should -Not -BeNullOrEmpty
        $config = Import-PowerShellDataFile -LiteralPath (Join-Path $script:Repo 'alm-config.psd1')
        $config.branches.main.developmentEnvironment | Should -Be 'Dev-main'
        $config.solutions[0].name | Should -Be 'ContosoCore'

        $closed = Invoke-CliTest -Arguments @('change-set', 'apply', 'combined', '--yes') -TargetPath $script:Repo
        $closed.ExitCode | Should -Be 4
        $closed.Envelope.errors[0].code | Should -Be 'changeset_closed'
    }

    It 'warns about moving branches and lets the user pin to a version tag' {
        $status = Invoke-CliTest -Arguments @('version', 'status') -TargetPath $script:Repo
        $status.ExitCode | Should -Be 0
        $status.Data.supported | Should -BeTrue
        $status.Data.floating | Should -BeTrue
        $latestTag = "v$(. (Join-Path $PSScriptRoot '../setup/common/version-profiles.ps1'); Get-AlmLatestReleaseVersion)"
        $status.Data.label | Should -Be $latestTag
        ($status.Envelope.warnings -join "`n") | Should -Match "version pin $([regex]::Escape($latestTag))"
        ($status.Envelope.warnings -join "`n") | Should -Match 'moving branch'

        $rejectedPin = Invoke-CliTest -Arguments @('version', 'pin', 'main', '--yes') -TargetPath $script:Repo
        $rejectedPin.ExitCode | Should -Be 2
        $rejectedPin.Envelope.errors[0].code | Should -Be 'invalid_value'
        (Import-PowerShellDataFile -LiteralPath (Join-Path $script:Repo 'alm-config.psd1')).ref | Should -Be 'main'

        $pin = Invoke-CliTest -Arguments @('version', 'pin', 'v1.37.1', '--yes') -TargetPath $script:Repo
        $pin.ExitCode | Should -Be 0
        (Import-PowerShellDataFile -LiteralPath (Join-Path $script:Repo 'alm-config.psd1')).ref | Should -Be 'v1.37.1'
        $pinned = Invoke-CliTest -Arguments @('version', 'status') -TargetPath $script:Repo
        $pinned.Data.floating | Should -BeFalse
        ($pinned.Envelope.warnings -join "`n") | Should -Not -Match 'moving branch'

        $commitSha = 'a' * 40
        $shaPin = Invoke-CliTest -Arguments @('version', 'pin', $commitSha, '--yes') -TargetPath $script:Repo
        $shaPin.ExitCode | Should -Be 0 -Because $(if ($shaPin.Envelope.errors) { $shaPin.Envelope.errors[0].message } else { 'no error' })
        (Import-PowerShellDataFile -LiteralPath (Join-Path $script:Repo 'alm-config.psd1')).ref | Should -Be $commitSha
    }

    It 'prevents access to features and config keys unsupported by an older profile' {
        $repo = New-CliTestRepository -Extra "    d365Apps = @(@{ uniqueName = 'CustomerService'; minimumVersion = '9.2.0' })"
        $path = Join-Path $repo 'alm-config.psd1'
        (Get-Content -LiteralPath $path -Raw).Replace("ref = 'main'", "ref = 'v1.26.1'") | Set-Content -LiteralPath $path -NoNewline

        $status = Invoke-CliTest -Arguments @('version', 'status') -TargetPath $repo
        $status.ExitCode | Should -Be 0
        $status.Data.label | Should -Be 'v1.26.1'
        $status.Data.capabilities | Should -Not -Contain 'd365-apps'
        @($status.Data.unsupportedConfigKeys | ForEach-Object { $_.Key }) | Should -Contain 'd365Apps'

        $blocked = Invoke-CliTest -Arguments @('d365-app', 'list') -TargetPath $repo
        $blocked.ExitCode | Should -Be 4
        $blocked.Envelope.errors[0].code | Should -Be 'feature_unsupported'

        $allowed = Invoke-CliTest -Arguments @('branch', 'list') -TargetPath $repo
        $allowed.ExitCode | Should -Be 0

        $validate = Invoke-CliTest -Arguments @('config', 'validate') -TargetPath $repo
        $validate.ExitCode | Should -Be 0
        $validate.Data.valid | Should -BeFalse
        ($validate.Data.issues | Where-Object { $_.Path -eq 'd365Apps' }).Count | Should -Be 1
    }

    It 'allows an explicit upgrade from an unknown profile while keeping other operations blocked' {
        $repo = New-CliTestRepository
        $path = Join-Path $repo 'alm-config.psd1'
        (Get-Content -LiteralPath $path -Raw).Replace("ref = 'main'", "ref = 'mystery-release'") | Set-Content -LiteralPath $path -NoNewline

        $status = Invoke-CliTest -Arguments @('version', 'status') -TargetPath $repo
        $status.ExitCode | Should -Be 0
        $status.Data.supported | Should -BeFalse
        $status.Data.supportedProfiles | Should -Contain 'v1.37.1'

        $blocked = Invoke-CliTest -Arguments @('d365-app', 'list') -TargetPath $repo
        $blocked.ExitCode | Should -Be 4
        $blocked.Envelope.errors[0].code | Should -Be 'version_profile_unsupported'

        $pin = Invoke-CliTest -Arguments @('version', 'pin', 'v1.37.1', '--yes') -TargetPath $repo
        $pin.ExitCode | Should -Be 0 -Because $(if ($pin.Envelope.errors) { $pin.Envelope.errors[0].message } else { 'no error' })
        (Import-PowerShellDataFile -LiteralPath $path).ref | Should -Be 'v1.37.1'
        $upgraded = Invoke-CliTest -Arguments @('version', 'status') -TargetPath $repo
        $upgraded.Data.supported | Should -BeTrue
        $upgraded.Data.profileId | Should -Be 'v1.37.1'
    }

    It 'offers optional upgrades and pins the selected version for setup' {
        $repo = New-CliTestRepository
        $path = Join-Path $repo 'alm-config.psd1'
        (Get-Content -LiteralPath $path -Raw).Replace("ref = 'main'", "ref = 'v1.26.1'") | Set-Content -LiteralPath $path -NoNewline

        $status = Invoke-CliTest -Arguments @('version', 'status') -TargetPath $repo
        $status.ExitCode | Should -Be 0
        # Only releases this checkout can generate are offered. There are none while an
        # unreleased change has moved the shared template version.
        $compatible = @(& {
                . (Join-Path $PSScriptRoot '../setup/common/shared-template-version.ps1'); . (Join-Path $PSScriptRoot '../setup/common/version-profiles.ps1')
                Get-AlmSupportedVersionProfiles | Where-Object { $_.TemplateVersion -eq (Get-AlmSharedTemplateVersion) } | ForEach-Object { $_.Label }
            })
        @($status.Data.upgradeOptions | ForEach-Object { $_.Label }) | Should -Be $compatible
        if ($compatible.Count -gt 0) { ($status.Envelope.warnings -join "`n") | Should -Match "optional upgrade to $([regex]::Escape($compatible[-1]))" }

        $noInput = Invoke-CliTest -Arguments @('setup', '--no-input', '--keep-floating', '--local', $repo) -NoTarget
        $noInput.ExitCode | Should -Be 2
        $noInput.Envelope.errors[0].code | Should -Be 'invalid_option'

        $badUpgrade = Invoke-CliTest -Arguments @('setup', '--upgrade-to', 'v1.26.1', '--local', $repo) -NoTarget
        $badUpgrade.ExitCode | Should -Be 2
        $badUpgrade.Envelope.errors[0].code | Should -Be 'invalid_value'

        $badVersion = Invoke-CliTest -Arguments @('setup', '--upgrade-to', 'v9.9.9', '--local', $repo) -NoTarget
        $badVersion.ExitCode | Should -Be 2
        $badVersion.Envelope.errors[0].code | Should -Be 'version_profile_unsupported'
        $badVersion.Envelope.errors[0].hint | Should -Match "alm4d-cli.zip from the 'v9.9.9' release"
    }

    It 'pins only the set that was given its own SharePoint site variable' {
        $repo = New-CliTestRepository
        foreach ($change in @(
                @('sharepoint', 'add', 'core', '--path', 'sharepoint/core'),
                @('sharepoint', 'add', 'intranet', '--path', 'sharepoint/intranet', '--site-url-env', 'INTRANET_URL')
            )) {
            $added = Invoke-CliTest -Arguments ($change + '--yes') -TargetPath $repo
            $added.ExitCode | Should -Be 0 -Because $(if ($added.Envelope.errors) { $added.Envelope.errors[0].message } else { 'no error' })
        }
        $pnp = (Import-PowerShellDataFile -LiteralPath (Join-Path $repo 'alm-config.psd1')).sharepointpnp
        $pnp.ContainsKey('siteUrlEnvironmentVariable') | Should -BeFalse
        $pnp.sets[0].ContainsKey('siteUrlEnvironmentVariable') | Should -BeFalse
        $pnp.sets[1].siteUrlEnvironmentVariable | Should -Be 'INTRANET_URL'
    }

    It 'recomputes a change-set plan after new intents and reports unknown change sets' {
        $null = Invoke-CliTest -Arguments @('branch', 'add', 'main', '--dev', 'Dev-main', '--change-set', 'evolving') -TargetPath $script:Repo
        $first = Invoke-CliTest -Arguments @('change-set', 'plan', 'evolving') -TargetPath $script:Repo
        $first.ExitCode | Should -Be 0
        $null = Invoke-CliTest -Arguments @('solution', 'add', 'ContosoCore', '--change-set', 'evolving') -TargetPath $script:Repo
        $second = Invoke-CliTest -Arguments @('change-set', 'plan', 'evolving') -TargetPath $script:Repo
        $second.ExitCode | Should -Be 0
        $second.Data.planId | Should -Not -Be $first.Data.planId

        $missing = Invoke-CliTest -Arguments @('change-set', 'plan', 'missing') -NoTarget
        $missing.ExitCode | Should -Be 4
        $missing.Envelope.errors[0].code | Should -Be 'changeset_not_found'
    }

    It 'requires confirmation for apply in non-interactive mode and rejects stale plans' {
        $null = Invoke-CliTest -Arguments @('branch', 'add', 'main', '--dev', 'Dev-main', '--change-set', 'stale-check') -TargetPath $script:Repo
        $plan = Invoke-CliTest -Arguments @('change-set', 'plan', 'stale-check') -TargetPath $script:Repo
        $confirm = Invoke-CliTest -Arguments @('apply', $plan.Data.planId) -NoTarget
        $confirm.ExitCode | Should -Be 6
        $confirm.Envelope.errors[0].code | Should -Be 'confirmation_required'

        Add-Content -LiteralPath (Join-Path $script:Repo 'alm-config.psd1') -Value "# external edit"
        $stale = Invoke-CliTest -Arguments @('apply', $plan.Data.planId, '--yes') -NoTarget
        $stale.ExitCode | Should -Be 4
        $stale.Envelope.errors[0].code | Should -Be 'plan_stale'
    }

    It 'ignores uncommitted configuration edits when planning runtime actions' {
        $repo = New-CliTestRepository -Extra "    branches = @{ main = @{ developmentEnvironment = 'Dev-main'; deploymentEnvironments = @('TEST') } }"
        $path = Join-Path $repo 'alm-config.psd1'
        (Get-Content -LiteralPath $path -Raw).Replace(
            "branches = @{ main = @{ developmentEnvironment = 'Dev-main'; deploymentEnvironments = @('TEST') } }",
            "branches = @{ main = @{ developmentEnvironment = 'Dev-main'; deploymentEnvironments = @('TEST') }; develop = @{ developmentEnvironment = 'Dev-develop' } }"
        ) | Set-Content -LiteralPath $path -NoNewline
        $stageDevelop = Invoke-CliTest -Arguments @('build', 'request', '--branch', 'develop', '--change-set', 'uncommitted-runtime') -TargetPath $repo
        $stageDevelop.ExitCode | Should -Be 0
        $planDevelop = Invoke-CliTest -Arguments @('change-set', 'plan', 'uncommitted-runtime') -TargetPath $repo
        $planDevelop.ExitCode | Should -Be 0
        $planDevelop.Data.status | Should -Be 'blocked'
        ($planDevelop.Data.blockers -join '; ') | Should -Match "Branch 'develop' is not configured"
        $stageMain = Invoke-CliTest -Arguments @('export', 'request', '--branch', 'main', '--change-set', 'committed-runtime') -TargetPath $repo
        $stageMain.ExitCode | Should -Be 0
        $planMain = Invoke-CliTest -Arguments @('change-set', 'plan', 'committed-runtime') -TargetPath $repo
        $planMain.ExitCode | Should -Be 0
        $planMain.Data.status | Should -Be 'ready'
    }

    It 'reads local target configuration from an explicit config source without changing the write target' {
        $repo = New-CliTestRepository
        $source = Join-Path $TestDrive ("config-source-" + [guid]::NewGuid().ToString('n') + '.psd1')
        $sourceText = "@{ provider = 'GitHub'; repository = 'acme/shared'; ref = 'v1.37.1'; branches = @{}; solutions = @() }"
        Set-Content -LiteralPath $source $sourceText -NoNewline
        Set-Content -LiteralPath (Join-Path $repo 'alm-config.psd1') $sourceText -NoNewline
        $status = Invoke-CliTest -Arguments @('version', 'status', '--local', $repo, '--config-source', $source) -NoTarget
        $status.ExitCode | Should -Be 0
        $status.Data.label | Should -Be 'v1.37.1'
        $status.Data.floating | Should -BeFalse
        $show = Invoke-CliTest -Arguments @('config', 'show', '--local', $repo, '--config-source', $source) -NoTarget
        $show.ExitCode | Should -Be 0
        $show.Data.ref | Should -Be 'v1.37.1'
        $write = Invoke-CliTest -Arguments @('branch', 'add', 'main', '--dev', 'Dev-main', '--local', $repo, '--config-source', $source, '--yes') -NoTarget
        $write.ExitCode | Should -Be 0 -Because $(if ($write.Envelope.errors) { $write.Envelope.errors[0].message } else { 'no error' })
        (Import-PowerShellDataFile -LiteralPath (Join-Path $repo 'alm-config.psd1')).ref | Should -Be 'v1.37.1'
        (Get-Content -LiteralPath $source -Raw) | Should -Be $sourceText
        $bad = Invoke-CliTest -Arguments @('version', 'status', '--github', 'acme/app', '--config-source', $source) -NoTarget
        $bad.ExitCode | Should -Be 2
        $bad.Envelope.errors[0].code | Should -Be 'invalid_option'
    }

    It 'rejects an action plan when the target configuration changed after planning' {
        $repo = New-CliTestRepository -Extra "    branches = @{ main = @{ developmentEnvironment = 'Dev-main' } }"
        $action = Invoke-CliTest -Arguments @('export', 'request', '--branch', 'main', '--change-set', 'stale-action') -TargetPath $repo
        $action.ExitCode | Should -Be 0
        $plan = Invoke-CliTest -Arguments @('change-set', 'plan', 'stale-action') -TargetPath $repo
        $plan.ExitCode | Should -Be 0
        $plan.Data.status | Should -Be 'ready'
        Add-Content -LiteralPath (Join-Path $repo 'alm-config.psd1') -Value "# changed after plan"
        $stale = Invoke-CliTest -Arguments @('apply', $plan.Data.planId, '--yes') -NoTarget
        $stale.ExitCode | Should -Be 4
        $stale.Envelope.errors[0].code | Should -Be 'plan_stale'
    }

    It 'rejects unknown options and conflicting change set targets' {
        $other = New-CliTestRepository
        $null = Invoke-CliTest -Arguments @('branch', 'add', 'main', '--dev', 'Dev-main', '--change-set', 'target-check') -TargetPath $script:Repo
        $conflict = Invoke-CliTest -Arguments @('branch', 'add', 'develop', '--change-set', 'target-check') -TargetPath $other
        $conflict.ExitCode | Should -Be 4
        $conflict.Envelope.errors[0].code | Should -Be 'changeset_target_mismatch'
    }

    It 'supports the main configuration resource groups in one change set' {
        $repo = New-CliTestRepository -Extra "    branches = @{ main = @{ developmentEnvironment = 'Dev-main'; deploymentEnvironments = @('TEST') } }"
        $changeSetName = 'resources'
        $first = Invoke-CliTest -Arguments @('d365-app', 'add', 'CustomerService', '--minimum-version', '9.2.0', '--change-set', $changeSetName) -TargetPath $repo
        $first.ExitCode | Should -Be 0
        foreach ($command in @(
                @('asset', 'add', 'assets/shared'),
                @('hook', 'set', 'postExport', '--path', 'hooks/post.ps1'),
                @('classic-pages', 'add', 'portal', '--path', 'sites/portal'),
                @('sharepoint', 'add', 'core', '--path', 'sharepoint/core'),
                @('infrastructure-module', 'add', 'infra/main.bicep', '--type', 'bicep', '--scope-type', 'resourceGroup'),
                @('data', 'add', 'products', '--table', 'contoso_product', '--path', 'data/products'),
                @('runtime', 'set', '--kind', 'pac', '--version', '2.0.0'),
                @('tuning', 'set', '--import-timeout', '3600', '--version-default', '1.0.0'),
                @('workaround', 'set', '--agent-file-attachment-paths', 'off'),
                @('deployment', 'set', '--promotion', 'environment-approval'),
                @('runner', 'set', '--provider', 'GitHub', '--runs-on', 'ubuntu-latest'),
                @('value-source', 'set', '--variables-mode', 'repository', '--variables-path', 'environments/{environment}.values.json', '--variables-branch', 'main', '--secrets-mode', 'keyVault', '--key-vault', 'contoso-kv', '--convention-template', '{environmentPrefix}-{name}', '--secret-mapping', 'DataverseEnvVar_contoso_ApiKey=TEST-MAIN-custom-api-key'),
                @('solution-check', 'set', '--enabled', 'on', '--fail-threshold', 'High')
            )) {
            $result = Invoke-CliTest -Arguments ($command + @('--change-set', $changeSetName)) -TargetPath $repo
            $result.ExitCode | Should -Be 0
        }
        $plan = Invoke-CliTest -Arguments @('change-set', 'plan', $changeSetName) -TargetPath $repo
        $plan.ExitCode | Should -Be 0
        $plan.Data.status | Should -Be 'ready'
        $apply = Invoke-CliTest -Arguments @('apply', $plan.Data.planId, '--yes') -NoTarget
        $apply.ExitCode | Should -Be 0
        $config = Import-PowerShellDataFile -LiteralPath (Join-Path $repo 'alm-config.psd1')
        $config.d365Apps.uniqueName | Should -Be 'CustomerService'
        $config.hooks.postExport | Should -Be 'hooks/post.ps1'
        $config.modules[0].type | Should -Be 'bicep'
        $config.pacCliVersion | Should -Be '2.0.0'
        $config.workarounds.agentFileAttachmentPaths | Should -BeFalse
        $config.GitHubDeploymentPromotionMode | Should -Be 'environment-approval'
        $config.environmentValueSources.variables.mode | Should -Be 'repository'
        $config.environmentValueSources.variables.file.path | Should -Be 'environments/{environment}.values.json'
        $config.environmentValueSources.variables.file.branch | Should -Be 'main'
        $config.environmentValueSources.secrets.mode | Should -Be 'keyVault'
        $config.environmentValueSources.secrets.keyVault.name | Should -Be 'contoso-kv'
        $config.environmentValueSources.secrets.keyVault.convention.template | Should -Be '{environmentPrefix}-{name}'
        $config.environmentValueSources.secrets.keyVault.secrets.DataverseEnvVar_contoso_ApiKey | Should -Be 'TEST-MAIN-custom-api-key'
    }

    It 'manages CMR apps and per-environment overrides through the CLI' {
        $repo = New-CliTestRepository
        $overridesJson = '{"shared-ref":{"authenticationType":"ServicePrincipalOauth","dataSets":{"current":{"datasetName":"$(DATASET)","dataSources":{"contact":{"tableName":"$(TABLE)"}}}}}}'
        $settingsJson = '{"showHeader":"$(SHOW_HEADER)"}'
        $add = Invoke-CliTest -Arguments @(
            'cmr', 'add', 'contacts',
            '--source-name-pattern', '^Contacts$',
            '--display-name', 'Contacts - $(ALM_ENVIRONMENT_NAME)',
            '--deployment-mode', 'source',
            '--connection-reference-overrides-json', $overridesJson,
            '--app-settings-json', $settingsJson,
            '--configuration-file', 'public/appsettings.json=appsettings.json',
            '--configuration-file', 'public/other.json',
            '--yes'
        ) -TargetPath $repo
        $add.ExitCode | Should -Be 0 -Because $(if ($add.Envelope.errors) { $add.Envelope.errors[0].message } else { 'no error' })
        $config = Import-PowerShellDataFile -LiteralPath (Join-Path $repo 'alm-config.psd1')
        $config.cmrApps.Count | Should -Be 1
        $config.cmrApps[0].key | Should -Be 'contacts'
        $config.cmrApps[0].deploymentMode | Should -Be 'source'
        $config.cmrApps[0].displayName | Should -Be 'Contacts - $(ALM_ENVIRONMENT_NAME)'
        $config.cmrApps[0].connectionReferenceOverrides.'shared-ref'.dataSets.current.dataSources.contact.tableName | Should -Be '$(TABLE)'
        $config.cmrApps[0].appSettings.showHeader | Should -Be '$(SHOW_HEADER)'
        @($config.cmrApps[0].configurationFiles).Count | Should -Be 2
        $config.cmrApps[0].configurationFiles[0].path | Should -Be 'public/appsettings.json'
        $config.cmrApps[0].configurationFiles[0].buildPath | Should -Be 'appsettings.json'

        $show = Invoke-CliTest -Arguments @('cmr', 'show', 'contacts') -TargetPath $repo
        $show.ExitCode | Should -Be 0
        $show.Data.app.key | Should -Be 'contacts'
        $list = Invoke-CliTest -Arguments @('cmr', 'list') -TargetPath $repo
        $list.ExitCode | Should -Be 0
        @($list.Data.apps).Count | Should -Be 1
        $validate = Invoke-CliTest -Arguments @('config', 'validate') -TargetPath $repo
        $validate.ExitCode | Should -Be 0
        $validate.Data.valid | Should -BeTrue

        $set = Invoke-CliTest -Arguments @(
            'cmr', 'set', 'contacts',
            '--display-name', 'Updated',
            '--app-settings-json', '{"showHeader":false}',
            '--configuration-file', 'public/runtime.json',
            '--role-assignments-json', '[{"role":"MicrosoftAppReader","principals":["alice@example.com"]}]',
            '--yes'
        ) -TargetPath $repo
        $set.ExitCode | Should -Be 0 -Because $(if ($set.Envelope.errors) { $set.Envelope.errors[0].message } else { 'no error' })
        $config = Import-PowerShellDataFile -LiteralPath (Join-Path $repo 'alm-config.psd1')
        $config.cmrApps[0].displayName | Should -Be 'Updated'
        $config.cmrApps[0].appSettings.showHeader | Should -BeFalse
        $config.cmrApps[0].roleAssignments[0].role | Should -Be 'MicrosoftAppReader'
        @($config.cmrApps[0].configurationFiles) | Should -Be @('public/runtime.json')

        $clear = Invoke-CliTest -Arguments @('cmr', 'set', 'contacts', '--connection-reference-overrides-json', '{}', '--app-settings-json', '{}', '--role-assignments-json', '[]', '--yes') -TargetPath $repo
        $clear.ExitCode | Should -Be 0 -Because $(if ($clear.Envelope.errors) { $clear.Envelope.errors[0].message } else { 'no error' })
        $config = Import-PowerShellDataFile -LiteralPath (Join-Path $repo 'alm-config.psd1')
        $config.cmrApps[0].ContainsKey('connectionReferenceOverrides') | Should -BeFalse
        $config.cmrApps[0].ContainsKey('appSettings') | Should -BeFalse
        $config.cmrApps[0].ContainsKey('roleAssignments') | Should -BeFalse

        $badJson = Invoke-CliTest -Arguments @('cmr', 'set', 'contacts', '--connection-reference-overrides-json', 'not-json', '--yes') -TargetPath $repo
        $badJson.ExitCode | Should -Be 2
        $badJson.Envelope.errors[0].code | Should -Be 'invalid_json'
        $badMode = Invoke-CliTest -Arguments @('cmr', 'set', 'contacts', '--deployment-mode', 'other', '--yes') -TargetPath $repo
        $badMode.ExitCode | Should -Be 2
        $badShape = Invoke-CliTest -Arguments @('cmr', 'set', 'contacts', '--app-settings-json', '[]', '--yes') -TargetPath $repo
        $badShape.ExitCode | Should -Be 2
        $missing = Invoke-CliTest -Arguments @('cmr', 'show', 'missing') -TargetPath $repo
        $missing.ExitCode | Should -Be 4
        $missing.Envelope.errors[0].code | Should -Be 'cmr_app_not_found'

        $remove = Invoke-CliTest -Arguments @('cmr', 'remove', 'contacts', '--yes') -TargetPath $repo
        $remove.ExitCode | Should -Be 0
        $config = Import-PowerShellDataFile -LiteralPath (Join-Path $repo 'alm-config.psd1')
        @($config.cmrApps).Count | Should -Be 0
    }

    It 'shows and removes environment value source overrides through the CLI' {
        $repo = New-CliTestRepository
        $badPath = Invoke-CliTest -Arguments @('value-source', 'set', '--variables-mode', 'repository', '--variables-path', '../values.json', '--variables-branch', 'main', '--yes') -TargetPath $repo
        $badPath.ExitCode | Should -Be 2
        $badPath.Envelope.errors[0].code | Should -Be 'invalid_value'
        $badVault = Invoke-CliTest -Arguments @('value-source', 'set', '--secrets-mode', 'keyVault', '--key-vault', 'bad_vault', '--yes') -TargetPath $repo
        $badVault.ExitCode | Should -Be 2
        $badVault.Envelope.errors[0].code | Should -Be 'invalid_value'
        (Import-PowerShellDataFile -LiteralPath (Join-Path $repo 'alm-config.psd1')).ContainsKey('environmentValueSources') | Should -BeFalse
        $setGlobal = Invoke-CliTest -Arguments @('value-source', 'set', '--variables-mode', 'repository', '--variables-path', 'environments/{environment}.values.json', '--variables-branch', 'main', '--yes') -TargetPath $repo
        $setGlobal.ExitCode | Should -Be 0
        $setOverride = Invoke-CliTest -Arguments @('value-source', 'set', '--environment', 'PROD', '--variables-mode', 'provider', '--yes') -TargetPath $repo
        $setOverride.ExitCode | Should -Be 0
        $shown = Invoke-CliTest -Arguments @('value-source', 'show') -TargetPath $repo
        $shown.ExitCode | Should -Be 0
        $shown.Data.environmentValueSources.variables.mode | Should -Be 'repository'
        $shown.Data.environmentValueSources.environments.PROD.variables.mode | Should -Be 'provider'
        $removedOverride = Invoke-CliTest -Arguments @('value-source', 'remove', '--environment', 'PROD', '--yes') -TargetPath $repo
        $removedOverride.ExitCode | Should -Be 0
        $removedAll = Invoke-CliTest -Arguments @('value-source', 'remove', '--yes') -TargetPath $repo
        $removedAll.ExitCode | Should -Be 0
        $config = Import-PowerShellDataFile -LiteralPath (Join-Path $repo 'alm-config.psd1')
        $config.ContainsKey('environmentValueSources') | Should -BeFalse
    }

    It 'reports validation errors as blockers in the plan' {
        $repo = New-CliTestRepository
        $changeSetName = 'validation-check'
        $null = Invoke-CliTest -Arguments @('branch', 'add', 'main', '--environment', 'TEST', '--change-set', $changeSetName, '--local', $repo) -NoTarget
        $null = Invoke-CliTest -Arguments @('branch', 'add', 'develop', '--environment', 'TEST', '--change-set', $changeSetName) -TargetPath $repo
        $plan = Invoke-CliTest -Arguments @('change-set', 'plan', $changeSetName) -TargetPath $repo
        $plan.ExitCode | Should -Be 0
        $plan.Data.status | Should -Be 'blocked'
        ($plan.Data.blockers -join '; ') | Should -Match 'already assigned'
        $apply = Invoke-CliTest -Arguments @('apply', $plan.Data.planId, '--yes') -NoTarget
        $apply.ExitCode | Should -Be 4
        $apply.Envelope.errors[0].code | Should -Be 'plan_blocked'
        $apply.Envelope.errors[0].retryable | Should -BeFalse
        $apply.Envelope.errors[0].hint | Should -Match 'create a new plan'
        ($apply.Data.blockers -join '; ') | Should -Match 'already assigned'
    }

    It 'fails a direct change that its blockers prevented, but not a plan of the same change' {
        $repo = New-CliTestRepository
        $path = Join-Path $repo 'alm-config.psd1'
        (Get-Content -LiteralPath $path -Raw) -replace "(?m)^\s*repository = .*$", '' | Set-Content -LiteralPath $path -NoNewline
        $before = Get-Content -LiteralPath $path -Raw

        $direct = Invoke-CliTest -Arguments @('solution', 'add', 'ContosoCore', '--yes') -TargetPath $repo
        $direct.ExitCode | Should -Be 4
        $direct.Envelope.exitCode | Should -Be 4
        $direct.Envelope.status | Should -Be 'blocked'
        $direct.Envelope.errors[0].code | Should -Be 'plan_blocked'
        $direct.Envelope.errors[0].message | Should -Match 'shared repository is required'
        $direct.Data.blockers.Count | Should -BeGreaterThan 0
        Get-Content -LiteralPath $path -Raw | Should -Be $before

        $null = Invoke-CliTest -Arguments @('solution', 'add', 'ContosoCore', '--change-set', 'blocked-check') -TargetPath $repo
        $plan = Invoke-CliTest -Arguments @('change-set', 'plan', 'blocked-check') -TargetPath $repo
        $plan.ExitCode | Should -Be 0
        $plan.Data.status | Should -Be 'blocked'
        $apply = Invoke-CliTest -Arguments @('change-set', 'apply', 'blocked-check', '--yes') -TargetPath $repo
        $apply.ExitCode | Should -Be 4
        $apply.Envelope.errors[0].code | Should -Be 'plan_blocked'
        $apply.Data.planId | Should -Not -Be $plan.Data.planId -Because 'a blocker outside the repository can be fixed without changing the change set'
        Get-Content -LiteralPath $path -Raw | Should -Be $before
    }

    It 'edits an application pinned to a recent release and names the tool to use for a newer one' {
        $repo = New-CliTestRepository
        $path = Join-Path $repo 'alm-config.psd1'
        (Get-Content -LiteralPath $path -Raw).Replace("ref = 'main'", "ref = 'v1.57.1'") | Set-Content -LiteralPath $path -NoNewline
        $status = Invoke-CliTest -Arguments @('version', 'status') -TargetPath $repo
        $status.Data.supported | Should -BeTrue
        $status.Data.label | Should -Be 'v1.57.1'
        $status.Data.floating | Should -BeFalse
        $edit = Invoke-CliTest -Arguments @('static-analysis', 'set', '--npm', 'off', '--yes') -TargetPath $repo
        $edit.ExitCode | Should -Be 0 -Because $(if ($edit.Envelope.errors) { $edit.Envelope.errors[0].message } else { 'no error' })

        (Get-Content -LiteralPath $path -Raw).Replace("ref = 'v1.57.1'", "ref = 'v99.0.0'") | Set-Content -LiteralPath $path -NoNewline
        $newer = Invoke-CliTest -Arguments @('static-analysis', 'set', '--npm', 'on', '--yes') -TargetPath $repo
        $newer.ExitCode | Should -Be 4
        $newer.Envelope.errors[0].hint | Should -Match "from the 'v99.0.0' release"
        $newerSetup = Invoke-CliTest -Arguments @('setup', '--yes') -TargetPath $repo
        $newerSetup.ExitCode | Should -Be 4
        $newerSetup.Envelope.errors[0].message | Should -Match 'newer than this version'
        (Import-PowerShellDataFile -LiteralPath $path).ref | Should -Be 'v99.0.0'
    }

    It 'exports and imports a portable plan bundle' {
        $null = Invoke-CliTest -Arguments @('branch', 'add', 'main', '--dev', 'Dev-main', '--change-set', 'bundle-check') -TargetPath $script:Repo
        $plan = Invoke-CliTest -Arguments @('change-set', 'plan', 'bundle-check') -TargetPath $script:Repo
        $bundle = Join-Path $TestDrive ("bundle-" + [guid]::NewGuid().ToString('n') + '.json')
        $export = Invoke-CliTest -Arguments @('plan', 'export', $plan.Data.planId, '--file', $bundle) -NoTarget
        $export.ExitCode | Should -Be 0
        $otherState = Join-Path $TestDrive ("state-" + [guid]::NewGuid().ToString('n'))
        $import = Invoke-CliTest -Arguments @('plan', 'import', '--file', $bundle) -StateDir $otherState -NoTarget
        $import.ExitCode | Should -Be 0
        $shown = Invoke-CliTest -Arguments @('plan', 'show', $plan.Data.planId) -StateDir $otherState -NoTarget
        $shown.ExitCode | Should -Be 0
        $apply = Invoke-CliTest -Arguments @('apply', $plan.Data.planId, '--yes', '--local', $script:Repo) -StateDir $otherState -NoTarget
        $apply.ExitCode | Should -Be 0 -Because $(if ($apply.Envelope.errors) { $apply.Envelope.errors[0].message } else { 'no error' })
        (Import-PowerShellDataFile -LiteralPath (Join-Path $script:Repo 'alm-config.psd1')).branches.main.developmentEnvironment | Should -Be 'Dev-main'
    }

    It 'rejects imported plans that escape the target repository with file paths' {
        $null = Invoke-CliTest -Arguments @('branch', 'add', 'main', '--dev', 'Dev-main', '--change-set', 'traversal-check') -TargetPath $script:Repo
        $plan = Invoke-CliTest -Arguments @('change-set', 'plan', 'traversal-check') -TargetPath $script:Repo
        $bundle = Join-Path $TestDrive ("bundle-" + [guid]::NewGuid().ToString('n') + '.json')
        $null = Invoke-CliTest -Arguments @('plan', 'export', $plan.Data.planId, '--file', $bundle) -NoTarget
        $tampered = Join-Path $TestDrive ("tampered-" + [guid]::NewGuid().ToString('n') + '.json')
        $document = Get-Content -LiteralPath $bundle -Raw | ConvertFrom-Json
        $document.plan.files[0].path = '../escaped.psd1'
        $document | ConvertTo-Json -Depth 60 | Set-Content -LiteralPath $tampered -Encoding utf8
        $otherState = Join-Path $TestDrive ("state-" + [guid]::NewGuid().ToString('n'))
        $import = Invoke-CliTest -Arguments @('plan', 'import', '--file', $tampered) -StateDir $otherState -NoTarget
        $import.ExitCode | Should -Be 0
        $apply = Invoke-CliTest -Arguments @('apply', $plan.Data.planId, '--yes', '--local', $script:Repo) -StateDir $otherState -NoTarget
        $apply.ExitCode | Should -Be 4
        $apply.Envelope.errors[0].code | Should -Be 'invalid_plan_path'
        Test-Path -LiteralPath (Join-Path (Split-Path -Parent $script:Repo) 'escaped.psd1') | Should -BeFalse
    }

    It 'binds imported local plans to an explicit matching target' {
        $null = Invoke-CliTest -Arguments @('branch', 'add', 'main', '--dev', 'Dev-main', '--change-set', 'import-target-check') -TargetPath $script:Repo
        $plan = Invoke-CliTest -Arguments @('change-set', 'plan', 'import-target-check') -TargetPath $script:Repo
        $bundle = Join-Path $TestDrive ("bundle-" + [guid]::NewGuid().ToString('n') + '.json')
        $null = Invoke-CliTest -Arguments @('plan', 'export', $plan.Data.planId, '--file', $bundle) -NoTarget
        $otherRepo = New-CliTestRepository
        $otherState = Join-Path $TestDrive ("state-" + [guid]::NewGuid().ToString('n'))
        $null = Invoke-CliTest -Arguments @('plan', 'import', '--file', $bundle) -StateDir $otherState -NoTarget

        $noTarget = Invoke-CliTest -Arguments @('apply', $plan.Data.planId, '--yes') -StateDir $otherState -NoTarget
        $noTarget.ExitCode | Should -Be 2
        $noTarget.Envelope.errors[0].code | Should -Be 'imported_plan_target_required'
        $mismatch = Invoke-CliTest -Arguments @('apply', $plan.Data.planId, '--yes', '--local', $otherRepo) -StateDir $otherState -NoTarget
        $mismatch.ExitCode | Should -Be 4
        $mismatch.Envelope.errors[0].code | Should -Be 'plan_target_mismatch'
        (Import-PowerShellDataFile -LiteralPath (Join-Path $otherRepo 'alm-config.psd1')).branches.Count | Should -Be 0

        $tampered = Join-Path $TestDrive ("tampered-target-" + [guid]::NewGuid().ToString('n') + '.json')
        $document = Get-Content -LiteralPath $bundle -Raw | ConvertFrom-Json
        $document.plan.selector.path = [System.IO.Path]::GetFullPath($otherRepo)
        $document | ConvertTo-Json -Depth 60 | Set-Content -LiteralPath $tampered -Encoding utf8
        $tamperedState = Join-Path $TestDrive ("state-" + [guid]::NewGuid().ToString('n'))
        $null = Invoke-CliTest -Arguments @('plan', 'import', '--file', $tampered) -StateDir $tamperedState -NoTarget
        $tamperedApply = Invoke-CliTest -Arguments @('apply', $plan.Data.planId, '--yes', '--local', $script:Repo) -StateDir $tamperedState -NoTarget
        $tamperedApply.ExitCode | Should -Be 4
        $tamperedApply.Envelope.errors[0].code | Should -Be 'plan_target_mismatch'

        $matching = Invoke-CliTest -Arguments @('apply', $plan.Data.planId, '--yes', '--local', $script:Repo) -StateDir $otherState -NoTarget
        $matching.ExitCode | Should -Be 0 -Because $(if ($matching.Envelope.errors) { $matching.Envelope.errors[0].message } else { 'no error' })
        (Import-PowerShellDataFile -LiteralPath (Join-Path $script:Repo 'alm-config.psd1')).branches.main.developmentEnvironment | Should -Be 'Dev-main'
    }

    It 'rejects unsafe state identifiers for reads, removals and imports' {
        $state = Join-Path $TestDrive ("state-" + [guid]::NewGuid().ToString('n'))
        $outside = Join-Path $TestDrive ("outside-" + [guid]::NewGuid().ToString('n') + '.json')
        Set-Content -LiteralPath $outside -Value '{"id":"outside"}' -NoNewline
        $relativeId = [System.IO.Path]::GetRelativePath((Join-Path $state 'plans'), $outside) -replace '\.json$', ''
        $show = Invoke-CliTest -Arguments @('plan', 'show', $relativeId) -StateDir $state -NoTarget
        $show.ExitCode | Should -Be 2
        $show.Envelope.errors[0].code | Should -Be 'invalid_state_id'
        $relativeChangeSetId = [System.IO.Path]::GetRelativePath((Join-Path $state 'changesets'), $outside) -replace '\.json$', ''
        $remove = Invoke-CliTest -Arguments @('change-set', 'remove', $relativeChangeSetId) -StateDir $state -NoTarget
        $remove.ExitCode | Should -Be 2
        $remove.Envelope.errors[0].code | Should -Be 'invalid_state_id'
        Test-Path -LiteralPath $outside | Should -BeTrue

        $null = Invoke-CliTest -Arguments @('branch', 'add', 'main', '--dev', 'Dev-main', '--change-set', 'unsafe-import-check') -TargetPath $script:Repo
        $plan = Invoke-CliTest -Arguments @('change-set', 'plan', 'unsafe-import-check') -TargetPath $script:Repo
        $bundle = Join-Path $TestDrive ("bundle-" + [guid]::NewGuid().ToString('n') + '.json')
        $null = Invoke-CliTest -Arguments @('plan', 'export', $plan.Data.planId, '--file', $bundle) -NoTarget
        $tampered = Join-Path $TestDrive ("unsafe-id-" + [guid]::NewGuid().ToString('n') + '.json')
        $document = Get-Content -LiteralPath $bundle -Raw | ConvertFrom-Json
        $document.plan.id = '../../escaped-plan'
        $document | ConvertTo-Json -Depth 60 | Set-Content -LiteralPath $tampered -Encoding utf8
        $importState = Join-Path $TestDrive ("state-" + [guid]::NewGuid().ToString('n'))
        $import = Invoke-CliTest -Arguments @('plan', 'import', '--file', $tampered) -StateDir $importState -NoTarget
        $import.ExitCode | Should -Be 2
        $import.Envelope.errors[0].code | Should -Be 'invalid_state_id'
        Test-Path -LiteralPath (Join-Path $TestDrive 'escaped-plan.json') | Should -BeFalse
    }

    It 'manages named hook entries and resolves the deployment order' {
        $repo = New-CliTestRepository
        $first = Invoke-CliTest -Arguments @('hook', 'set', 'afterPublish', '--name', 'pages', '--path', 'hooks/pages.ps1', '--depends-on', 'phase:customizationsPublished', '--yes') -TargetPath $repo
        $first.ExitCode | Should -Be 0 -Because $(if ($first.Envelope.errors) { $first.Envelope.errors[0].message } else { 'no error' })
        $second = Invoke-CliTest -Arguments @('hook', 'set', 'afterPublish', '--name', 'second', '--path', 'hooks/second.ps1', '--depends-on', 'hook:pages', '--yes') -TargetPath $repo
        $second.ExitCode | Should -Be 0 -Because $(if ($second.Envelope.errors) { $second.Envelope.errors[0].message } else { 'no error' })
        $config = Import-PowerShellDataFile -LiteralPath (Join-Path $repo 'alm-config.psd1')
        @($config.hooks.afterPublish).Count | Should -Be 2
        ($config.hooks.afterPublish | Where-Object { $_.name -eq 'pages' }).dependsOn | Should -Contain 'phase:customizationsPublished'

        $show = Invoke-CliTest -Arguments @('hook', 'show', 'afterPublish') -TargetPath $repo
        $show.ExitCode | Should -Be 0
        @($show.Data.entries).Count | Should -Be 2
        @($show.Data.entries | Where-Object { $_.name -eq 'second' })[0].script | Should -Be 'hooks/second.ps1'
        @($show.Data.entries | Where-Object { $_.name -eq 'second' })[0].dependsOn | Should -Contain 'hook:pages'
        $list = Invoke-CliTest -Arguments @('hook', 'list') -TargetPath $repo
        $list.ExitCode | Should -Be 0
        @($list.Data.hooks.afterPublish).Count | Should -Be 2

        $legacy = Invoke-CliTest -Arguments @('hook', 'set', 'afterPublish', '--path', 'hooks/plain.ps1', '--yes') -TargetPath $repo
        $legacy.ExitCode | Should -Be 4
        $legacy.Envelope.errors[0].code | Should -Be 'named_hooks_present'

        $remove = Invoke-CliTest -Arguments @('hook', 'remove', 'afterPublish', '--name', 'pages', '--yes') -TargetPath $repo
        $remove.ExitCode | Should -Be 4
        $remove.Data.status | Should -Be 'blocked'
        $remove.Envelope.errors[0].code | Should -Be 'plan_blocked'
        (Import-PowerShellDataFile -LiteralPath (Join-Path $repo 'alm-config.psd1')).hooks.afterPublish.Count | Should -Be 2
        $remove = Invoke-CliTest -Arguments @('hook', 'remove', 'afterPublish', '--name', 'second', '--yes') -TargetPath $repo
        $remove.ExitCode | Should -Be 0 -Because $(if ($remove.Envelope.errors) { $remove.Envelope.errors[0].message } else { 'no error' })
        $config = Import-PowerShellDataFile -LiteralPath (Join-Path $repo 'alm-config.psd1')
        @($config.hooks.afterPublish).Count | Should -Be 1
        $config.hooks.afterPublish[0].name | Should -Be 'pages'

        $validate = Invoke-CliTest -Arguments @('config', 'validate') -TargetPath $repo
        $validate.ExitCode | Should -Be 0
        $validate.Data.valid | Should -BeTrue

        $phases = Invoke-CliTest -Arguments @('deployment-order', 'show') -TargetPath $repo
        $phases.ExitCode | Should -Be 0
        @($phases.Data.phases | ForEach-Object { $_.name }) | Should -Contain 'preImport'
        @($phases.Data.phases | ForEach-Object { $_.name }) | Should -Contain 'afterPublish'
        @($phases.Data.phases | ForEach-Object { $_.name }) | Should -Contain 'beforeData'
        @($phases.Data.phases | ForEach-Object { $_.name }) | Should -Contain 'afterSharePoint'

        $plan = Invoke-CliTest -Arguments @('deployment-order', 'plan') -TargetPath $repo
        $plan.ExitCode | Should -Be 0 -Because $(if ($plan.Envelope.errors) { $plan.Envelope.errors[0].message } else { 'no error' })
        @($plan.Data.hooks | Where-Object { $_.name -eq 'pages' })[0].phase | Should -Be 'afterPublish'
    }

    It 'accepts new hook stages and reports them in config validation' {
        $repo = New-CliTestRepository
        $set = Invoke-CliTest -Arguments @('hook', 'set', 'preSolutionImport', '--name', 'before-import', '--path', 'hooks/pre.ps1', '--depends-on', 'phase:preImport', '--yes') -TargetPath $repo
        $set.ExitCode | Should -Be 0 -Because $(if ($set.Envelope.errors) { $set.Envelope.errors[0].message } else { 'no error' })
        $unnamedDependency = Invoke-CliTest -Arguments @('hook', 'set', 'afterPublish', '--path', 'hooks/plain.ps1', '--depends-on', 'phase:postImport', '--yes') -TargetPath $repo
        $unnamedDependency.ExitCode | Should -Be 2
        $unnamedDependency.Envelope.errors[0].code | Should -Be 'missing_option'
        $validate = Invoke-CliTest -Arguments @('config', 'validate') -TargetPath $repo
        $validate.ExitCode | Should -Be 0
        $validate.Data.valid | Should -BeTrue
        @($validate.Data.issues | Where-Object { $_.Path -like 'hooks.*' }).Count | Should -Be 0
    }

    It 'edits shorthand data entries and validates dependsOn references' {
        $extra = @'
    data = @('contoso_item')
    solutions = @(@{ name = 'Core'; codeSites = @('sites/web') })
    sharepointpnp = @{ sets = @(@{ name = 'core'; path = 'sharepoint/core' }) }
    modules = @(@{ type = 'bicep'; path = 'infra/main.bicep' })
    classicPowerPagesSites = @(@{ name = 'portal'; path = 'sites/portal' })
    cmrApps = @(@{ key = 'crm' })
'@
        $repo = New-CliTestRepository -Extra $extra
        $dataSet = Invoke-CliTest -Arguments @('data', 'set', 'contoso_item', '--path', 'data/items', '--yes') -TargetPath $repo
        $dataSet.ExitCode | Should -Be 0 -Because $(if ($dataSet.Envelope.errors) { $dataSet.Envelope.errors[0].message } else { 'no error' })
        $config = Import-PowerShellDataFile -LiteralPath (Join-Path $repo 'alm-config.psd1')
        $config.data[0].tableName | Should -Be 'contoso_item'
        $config.data[0].path | Should -Be 'data/items'

        $sharePoint = Invoke-CliTest -Arguments @('sharepoint', 'set', 'core', '--depends-on', 'data:contoso_item', '--yes') -TargetPath $repo
        $sharePoint.ExitCode | Should -Be 0 -Because $(if ($sharePoint.Envelope.errors) { $sharePoint.Envelope.errors[0].message } else { 'no error' })
        $module = Invoke-CliTest -Arguments @('infrastructure-module', 'set', 'infra/main.bicep', '--depends-on', 'sharepoint:core', '--yes') -TargetPath $repo
        $module.ExitCode | Should -Be 0 -Because $(if ($module.Envelope.errors) { $module.Envelope.errors[0].message } else { 'no error' })
        $classic = Invoke-CliTest -Arguments @('classic-pages', 'set', 'portal', '--depends-on', 'module:infra/main.bicep', '--yes') -TargetPath $repo
        $classic.ExitCode | Should -Be 0 -Because $(if ($classic.Envelope.errors) { $classic.Envelope.errors[0].message } else { 'no error' })
        $cmr = Invoke-CliTest -Arguments @('cmr', 'set', 'crm', '--depends-on', 'classicSite:portal', '--yes') -TargetPath $repo
        $cmr.ExitCode | Should -Be 0 -Because $(if ($cmr.Envelope.errors) { $cmr.Envelope.errors[0].message } else { 'no error' })
        $codeSite = Invoke-CliTest -Arguments @('solution', 'code-site', 'set', 'Core', 'sites/web', '--depends-on', 'cmrApp:crm', '--yes') -TargetPath $repo
        $codeSite.ExitCode | Should -Be 0 -Because $(if ($codeSite.Envelope.errors) { $codeSite.Envelope.errors[0].message } else { 'no error' })

        $config = Import-PowerShellDataFile -LiteralPath (Join-Path $repo 'alm-config.psd1')
        $config.sharepointpnp.sets[0].dependsOn | Should -Contain 'data:contoso_item'
        $config.modules[0].dependsOn | Should -Contain 'sharepoint:core'
        $config.classicPowerPagesSites[0].dependsOn | Should -Contain 'module:infra/main.bicep'
        $config.cmrApps[0].dependsOn | Should -Contain 'classicSite:portal'
        $config.solutions[0].codeSites[0].dependsOn | Should -Contain 'cmrApp:crm'

        $showCodeSites = Invoke-CliTest -Arguments @('solution', 'code-site', 'show', 'Core', 'sites/web') -TargetPath $repo
        $showCodeSites.ExitCode | Should -Be 0
        $showCodeSites.Data.codeSites[0].path | Should -Be 'sites/web'
        $showCodeSites.Data.codeSites[0].dependsOn | Should -Contain 'cmrApp:crm'

        foreach ($command in @(
                @('sharepoint', 'set', 'core', '--depends-on', 'nope'),
                @('infrastructure-module', 'set', 'infra/main.bicep', '--depends-on', 'nope'),
                @('classic-pages', 'set', 'portal', '--depends-on', 'nope'),
                @('cmr', 'set', 'crm', '--depends-on', 'nope'),
                @('data', 'set', 'contoso_item', '--depends-on', 'nope'),
                @('solution', 'code-site', 'set', 'Core', 'sites/web', '--depends-on', 'nope')
            )) {
            $invalid = Invoke-CliTest -Arguments ($command + @('--yes')) -TargetPath $repo
            $invalid.ExitCode | Should -Be 2
            $invalid.Envelope.errors[0].code | Should -Be 'invalid_dependency'
        }
        $self = Invoke-CliTest -Arguments @('data', 'set', 'contoso_item', '--depends-on', 'data:contoso_item', '--yes') -TargetPath $repo
        $self.ExitCode | Should -Be 2
        $self.Envelope.errors[0].code | Should -Be 'invalid_dependency'
        (Import-PowerShellDataFile -LiteralPath (Join-Path $repo 'alm-config.psd1')).cmrApps[0].dependsOn | Should -Contain 'classicSite:portal'

        $codeSiteAdd = Invoke-CliTest -Arguments @('solution', 'code-site', 'add', 'Core', 'sites/other', '--depends-on', 'codeSite:sites/web', '--yes') -TargetPath $repo
        $codeSiteAdd.ExitCode | Should -Be 0 -Because $(if ($codeSiteAdd.Envelope.errors) { $codeSiteAdd.Envelope.errors[0].message } else { 'no error' })
        $codeSiteRemove = Invoke-CliTest -Arguments @('solution', 'code-site', 'remove', 'Core', 'sites/other', '--yes') -TargetPath $repo
        $codeSiteRemove.ExitCode | Should -Be 0 -Because $(if ($codeSiteRemove.Envelope.errors) { $codeSiteRemove.Envelope.errors[0].message } else { 'no error' })

        $validate = Invoke-CliTest -Arguments @('config', 'validate') -TargetPath $repo
        $validate.ExitCode | Should -Be 0
        $validate.Data.valid | Should -BeTrue
    }

    It 'bounds parallelism settings and rejects config diff change-set selection' {
        $repo = New-CliTestRepository
        $badData = Invoke-CliTest -Arguments @('data', 'parallel', 'set', '--max-parallel', '9', '--yes') -TargetPath $repo
        $badData.ExitCode | Should -Be 2
        $badData.Envelope.errors[0].code | Should -Be 'invalid_value'
        $goodData = Invoke-CliTest -Arguments @('data', 'parallel', 'set', '--max-parallel', '5', '--yes') -TargetPath $repo
        $goodData.ExitCode | Should -Be 0 -Because $(if ($goodData.Envelope.errors) { $goodData.Envelope.errors[0].message } else { 'no error' })
        $showData = Invoke-CliTest -Arguments @('data', 'parallel', 'show') -TargetPath $repo
        $showData.ExitCode | Should -Be 0
        $showData.Data.maxParallel | Should -Be 5

        $badExport = Invoke-CliTest -Arguments @('tuning', 'set', '--export-max-parallel', '9', '--yes') -TargetPath $repo
        $badExport.ExitCode | Should -Be 2
        $badExport.Envelope.errors[0].code | Should -Be 'invalid_value'
        $goodBuild = Invoke-CliTest -Arguments @('tuning', 'set', '--build-max-parallel', '3', '--use-package-deployer', 'on', '--yes') -TargetPath $repo
        $goodBuild.ExitCode | Should -Be 0
        (Import-PowerShellDataFile -LiteralPath (Join-Path $repo 'alm-config.psd1')).usePackageDeployer | Should -BeTrue
        $tuningShow = Invoke-CliTest -Arguments @('tuning', 'show') -TargetPath $repo
        $tuningShow.ExitCode | Should -Be 0
        $tuningShow.Data.usePackageDeployer | Should -BeTrue
        $invalidBool = Invoke-CliTest -Arguments @('config', 'validate') -TargetPath $repo
        $invalidBool.ExitCode | Should -Be 0

        $badPackageDeployer = New-CliTestRepository -Extra "    usePackageDeployer = 'true'"
        $badValidate = Invoke-CliTest -Arguments @('config', 'validate') -TargetPath $badPackageDeployer
        $badValidate.ExitCode | Should -Be 0
        $badValidate.Data.valid | Should -BeFalse
        @($badValidate.Data.issues | Where-Object { $_.Path -eq 'usePackageDeployer' }).Count | Should -Be 1

        $badBuild = Invoke-CliTest -Arguments @('tuning', 'set', '--build-max-parallel', '0', '--yes') -TargetPath $repo
        $badBuild.ExitCode | Should -Be 2
        $badBuild.Envelope.errors[0].code | Should -Be 'invalid_value'

        $diff = Invoke-CliTest -Arguments @('config', 'diff', '--change-set', 'check') -TargetPath $repo
        $diff.ExitCode | Should -Be 2
        $diff.Envelope.errors[0].code | Should -Be 'invalid_option'

        $invalidRepo = New-CliTestRepository -Extra "    data = @(@{ tableName = 'contoso_item'; name = 'items'; dependsOn = @('data:missing') })"
        $invalidPlan = Invoke-CliTest -Arguments @('deployment-order', 'plan') -TargetPath $invalidRepo
        $invalidPlan.ExitCode | Should -Be 2
        $invalidPlan.Envelope.errors[0].code | Should -Be 'invalid_deployment_order'
    }
}

Describe 'alm4d secrets and actions' {
    BeforeEach {
        $script:State = Join-Path $TestDrive ("state-" + [guid]::NewGuid().ToString('n'))
        $script:Repo = New-CliTestRepository
    }

    It 'keeps secret input out of change sets and plans' {
        $secretFile = Join-Path $TestDrive 'secret.txt'
        Set-Content -LiteralPath $secretFile -Value 'not-a-real-secret-value' -NoNewline
        $stage = Invoke-CliTest -Arguments @('value', 'set', 'CLIENT_SECRET', '--environment', 'TEST', '--secret', '--secret-file', $secretFile, '--change-set', 'secret-check') -TargetPath $script:Repo
        $stage.ExitCode | Should -Be 0
        $changeSetText = Get-Content -LiteralPath (Join-Path (Join-Path $script:State 'changesets') "$($stage.Data.changeSetId).json") -Raw
        $changeSetText | Should -Not -Match 'not-a-real-secret-value'
        $plan = Invoke-CliTest -Arguments @('change-set', 'plan', 'secret-check') -TargetPath $script:Repo
        $plan.ExitCode | Should -Be 0
        $planText = Get-Content -LiteralPath (Join-Path (Join-Path $script:State 'plans') "$($plan.Data.planId).json") -Raw
        $planText | Should -Not -Match 'not-a-real-secret-value'
        $plan.Data.actions[0].type | Should -Be 'provider.value.set'
        $plan.Data.actions[0].payload.secret | Should -BeTrue
    }

    It 'stages day-2 actions separately from configuration intents' {
        $action = Invoke-CliTest -Arguments @('export', 'request', '--branch', 'main', '--change-set', 'action-check') -TargetPath $script:Repo
        $action.ExitCode | Should -Be 0
        $action.Data.kind | Should -Be 'Action'
        $plan = Invoke-CliTest -Arguments @('change-set', 'plan', 'action-check') -TargetPath $script:Repo
        $plan.ExitCode | Should -Be 0
        $plan.Data.actions[0].type | Should -Be 'pipeline.dispatch'
        $plan.Data.actions[0].payload.operation | Should -Be 'export'

        $config = Invoke-CliTest -Arguments @('branch', 'add', 'main', '--dev', 'Dev-main', '--change-set', 'action-check') -TargetPath $script:Repo
        $config.ExitCode | Should -Be 4
        $config.Envelope.errors[0].code | Should -Be 'changeset_kind_mismatch'
    }

    It 'plans repository initialization as reviewable file writes' {
        $empty = Join-Path $TestDrive ("empty-" + [guid]::NewGuid().ToString('n'))
        $null = New-Item -ItemType Directory -Path $empty -Force
        $existing = Join-Path $empty 'README.md'
        Set-Content -LiteralPath $existing -Value 'keep me' -NoNewline
        $stage = Invoke-CliTest -Arguments @('repo', 'initialize', '--change-set', 'init-check', '--local', $empty) -NoTarget
        if ($stage.ExitCode -ne 0) { $stage.Envelope.errors[0].message | Should -BeNullOrEmpty }
        $stage.ExitCode | Should -Be 0
        $plan = Invoke-CliTest -Arguments @('change-set', 'plan', 'init-check') -TargetPath $empty
        $plan.ExitCode | Should -Be 0
        @($plan.Data.files | Where-Object { $_.path -eq 'README.md' }).Count | Should -Be 0
        @($plan.Data.files | Where-Object { $_.path -eq 'AGENTS.md' }).Count | Should -Be 1
        $apply = Invoke-CliTest -Arguments @('apply', $plan.Data.planId, '--yes') -NoTarget
        $apply.ExitCode | Should -Be 0
        Get-Content -LiteralPath $existing -Raw | Should -Be 'keep me'
        Test-Path -LiteralPath (Join-Path $empty 'alm-config.psd1') | Should -BeTrue
    }

    It 'returns a configuration-derived dashboard snapshot without provider calls when local' {
        $repo = New-CliTestRepository -Extra "    branches = @{ main = @{ developmentEnvironment = 'Dev-main'; deploymentEnvironments = @('TEST') } }"
        $snapshot = Invoke-CliTest -Arguments @('dashboard', 'snapshot') -TargetPath $repo
        $snapshot.ExitCode | Should -Be 0
        $snapshot.Data.branches[0].name | Should -Be 'main'
    }
}

Describe 'alm4d fabric configuration' {
    BeforeEach {
        $script:State = Join-Path $TestDrive ("state-" + [guid]::NewGuid().ToString('n'))
        $script:Repo = New-CliTestRepository
    }

    It 'adds, lists, shows, updates and removes Power BI and Fabric workspaces' {
        $runtime = Invoke-CliTest -Arguments @('runtime', 'set', '--kind', 'fabric', '--version', '1.9.0', '--yes') -TargetPath $script:Repo
        $runtime.ExitCode | Should -Be 0
        $add = Invoke-CliTest -Arguments @('fabric', 'add', 'sales', '--path', 'fabric/sales', '--workspace-id-env', 'FABRIC_WORKSPACE_SALES', '--item-types', 'SemanticModel', '--parameter-file', 'parameter.yml', '--yes') -TargetPath $script:Repo
        $add.ExitCode | Should -Be 0
        $list = Invoke-CliTest -Arguments @('fabric', 'list') -TargetPath $script:Repo
        $list.ExitCode | Should -Be 0
        $list.Data.fabricCliVersion | Should -Be '1.9.0'
        $list.Data.workspaces[0].name | Should -Be 'sales'
        $list.Data.workspaces[0].workspaceIdEnvironmentVariable | Should -Be 'FABRIC_WORKSPACE_SALES'
        $show = Invoke-CliTest -Arguments @('fabric', 'show', 'sales') -TargetPath $script:Repo
        $show.ExitCode | Should -Be 0
        $show.Data.workspace.path | Should -Be 'fabric/sales'
        $set = Invoke-CliTest -Arguments @('fabric', 'set', 'sales', '--unpublish', 'on', '--yes') -TargetPath $script:Repo
        $set.ExitCode | Should -Be 0
        $showUpdated = Invoke-CliTest -Arguments @('fabric', 'show', 'sales') -TargetPath $script:Repo
        $showUpdated.Data.workspace.unpublish | Should -BeTrue
        $remove = Invoke-CliTest -Arguments @('fabric', 'remove', 'sales', '--yes') -TargetPath $script:Repo
        $remove.ExitCode | Should -Be 0
        $missing = Invoke-CliTest -Arguments @('fabric', 'show', 'sales') -TargetPath $script:Repo
        $missing.ExitCode | Should -Be 4
        $missing.Envelope.errors[0].code | Should -Be 'fabric_workspace_not_found'
    }

    It 'omits itemTypes for an unscoped Fabric workspace' {
        $add = Invoke-CliTest -Arguments @('fabric', 'add', 'marketing', '--path', 'fabric/marketing', '--workspace-id-env', 'FABRIC_WORKSPACE_MARKETING', '--yes') -TargetPath $script:Repo
        $add.ExitCode | Should -Be 0
        $config = Import-PowerShellDataFile -LiteralPath (Join-Path $script:Repo 'alm-config.psd1')
        $workspace = @($config.fabric.workspaces | Where-Object { $_.name -eq 'marketing' })[0]
        $workspace.ContainsKey('itemTypes') | Should -BeFalse
        $show = Invoke-CliTest -Arguments @('fabric', 'show', 'marketing') -TargetPath $script:Repo
        $show.ExitCode | Should -Be 0
        @($show.Data.workspace.PSObject.Properties.Name) | Should -Not -Contain 'itemTypes'
    }

    It 'validates Fabric configuration through the CLI and rejects invalid operations' {
        $missingPath = Invoke-CliTest -Arguments @('fabric', 'add', 'sales', '--workspace-id-env', 'FABRIC_WORKSPACE_SALES', '--yes') -TargetPath $script:Repo
        $missingPath.ExitCode | Should -Be 2
        $missingPath.Envelope.errors[0].code | Should -Be 'missing_option'
        $missingEnv = Invoke-CliTest -Arguments @('fabric', 'add', 'sales', '--path', 'fabric/sales', '--yes') -TargetPath $script:Repo
        $missingEnv.ExitCode | Should -Be 2
        $missingEnv.Envelope.errors[0].code | Should -Be 'missing_option'
        $badVersion = Invoke-CliTest -Arguments @('runtime', 'set', '--kind', 'fabric', '--version', 'not-a-version', '--yes') -TargetPath $script:Repo
        $badVersion.ExitCode | Should -Be 2
        $badVersion.Envelope.errors[0].code | Should -Be 'invalid_value'
        $setMissing = Invoke-CliTest -Arguments @('fabric', 'set', 'missing', '--path', 'fabric/missing', '--yes') -TargetPath $script:Repo
        $setMissing.ExitCode | Should -Be 4
        $setMissing.Envelope.errors[0].code | Should -Be 'fabric_workspace_not_found'
        $invalidPath = Invoke-CliTest -Arguments @('fabric', 'add', 'sales', '--path', '../outside', '--workspace-id-env', 'FABRIC_WORKSPACE_SALES', '--yes') -TargetPath $script:Repo
        $invalidPath.ExitCode | Should -Be 2
        $invalidPath.Envelope.errors[0].code | Should -Be 'invalid_value'
        $invalidUnpublish = Invoke-CliTest -Arguments @('fabric', 'add', 'sales', '--path', 'fabric/sales', '--workspace-id-env', 'FABRIC_WORKSPACE_SALES', '--unpublish', 'on', '--yes') -TargetPath $script:Repo
        $invalidUnpublish.ExitCode | Should -Be 2
        $invalidUnpublish.Envelope.errors[0].message | Should -Match 'must specify item types when unpublish'
    }
}

Describe 'alm4d Playwright configuration' {
    BeforeEach {
        $script:State = Join-Path $TestDrive ("state-" + [guid]::NewGuid().ToString('n'))
        $script:Repo = New-CliTestRepository
    }

    It 'shows, sets and lists Playwright UI test settings and account slots' {
        $show = Invoke-CliTest -Arguments @('playwright', 'show') -TargetPath $script:Repo
        $show.ExitCode | Should -Be 0
        $show.Data.enabled | Should -BeFalse
        $show.Data.path | Should -Be 'tests/playwright'
        $show.Data.accountAuthentication | Should -Be 'Password'

        $set = Invoke-CliTest -Arguments @('playwright', 'set', '--enabled', 'on', '--path', 'tests/ui', '--run-on', 'preExport', '--run-on', 'postDeploy', '--fail-operation', 'off', '--timeout-minutes', '45', '--account-authentication', 'Certificate', '--environment-mode', 'All', '--excluded-environments', 'PROD', '--dev-workflow', 'off', '--yes') -TargetPath $script:Repo
        $set.ExitCode | Should -Be 0
        $updated = Invoke-CliTest -Arguments @('playwright', 'show') -TargetPath $script:Repo
        $updated.ExitCode | Should -Be 0
        $updated.Data.enabled | Should -BeTrue
        $updated.Data.path | Should -Be 'tests/ui'
        $updated.Data.runOn | Should -Be @('preExport', 'postDeploy')
        $updated.Data.failOperation | Should -BeFalse
        $updated.Data.timeoutMinutes | Should -Be 45
        $updated.Data.accountAuthentication | Should -Be 'Certificate'
        $updated.Data.environmentMode | Should -Be 'All'
        $updated.Data.excludedEnvironments | Should -Be @('PROD')
        $updated.Data.devWorkflow | Should -BeFalse

        $addMaker = Invoke-CliTest -Arguments @('playwright', 'account', 'add', 'maker', '--yes') -TargetPath $script:Repo
        $addMaker.ExitCode | Should -Be 0
        $addApprover = Invoke-CliTest -Arguments @('playwright', 'account', 'add', 'approver', '--yes') -TargetPath $script:Repo
        $addApprover.ExitCode | Should -Be 0
        $list = Invoke-CliTest -Arguments @('playwright', 'account', 'list') -TargetPath $script:Repo
        $list.ExitCode | Should -Be 0
        $list.Data.accountAuthentication | Should -Be 'Certificate'
        $list.Data.accounts.Count | Should -Be 2
        $list.Data.accounts[0].slot | Should -Be 'maker'
        $list.Data.accounts[0].usernameVariable | Should -Be 'ALM_TEST_MAKER_USERNAME'
        $list.Data.accounts[0].certificateVariable | Should -Be 'ALM_TEST_MAKER_CERTIFICATE'
        $list.Data.accounts[0].certificatePasswordVariable | Should -Be 'ALM_TEST_MAKER_CERTIFICATE_PASSWORD'

        $remove = Invoke-CliTest -Arguments @('playwright', 'account', 'remove', 'maker', '--yes') -TargetPath $script:Repo
        $remove.ExitCode | Should -Be 0
        $listAfter = Invoke-CliTest -Arguments @('playwright', 'account', 'list') -TargetPath $script:Repo
        $listAfter.Data.accounts.Count | Should -Be 1
        $listAfter.Data.accounts[0].slot | Should -Be 'approver'

        $duplicate = Invoke-CliTest -Arguments @('playwright', 'account', 'add', 'approver', '--yes') -TargetPath $script:Repo
        $duplicate.ExitCode | Should -Be 4
        $duplicate.Envelope.errors[0].code | Should -Be 'playwright_account_exists'
        $missing = Invoke-CliTest -Arguments @('playwright', 'account', 'remove', 'missing', '--yes') -TargetPath $script:Repo
        $missing.ExitCode | Should -Be 4
        $missing.Envelope.errors[0].code | Should -Be 'playwright_account_not_found'
    }

    It 'rejects invalid Playwright options and account slot names' {
        $stage = Invoke-CliTest -Arguments @('playwright', 'set', '--run-on', 'midnight', '--yes') -TargetPath $script:Repo
        $stage.ExitCode | Should -Be 2
        $stage.Envelope.errors[0].code | Should -Be 'invalid_value'

        $authentication = Invoke-CliTest -Arguments @('playwright', 'set', '--account-authentication', 'Sso', '--yes') -TargetPath $script:Repo
        $authentication.ExitCode | Should -Be 2
        $authentication.Envelope.errors[0].code | Should -Be 'invalid_value'

        $timeout = Invoke-CliTest -Arguments @('playwright', 'set', '--timeout-minutes', '0', '--yes') -TargetPath $script:Repo
        $timeout.ExitCode | Should -Be 2
        $timeout.Envelope.errors[0].code | Should -Be 'invalid_value'

        $slot = Invoke-CliTest -Arguments @('playwright', 'account', 'add', 'Bad-Slot', '--yes') -TargetPath $script:Repo
        $slot.ExitCode | Should -Be 2
        $slot.Envelope.errors[0].code | Should -Be 'invalid_value'
    }

    It 'reports missing accounts and environments as configuration warnings' {
        $set = Invoke-CliTest -Arguments @('playwright', 'set', '--enabled', 'on', '--yes') -TargetPath $script:Repo
        $set.ExitCode | Should -Be 0
        $validate = Invoke-CliTest -Arguments @('config', 'validate') -TargetPath $script:Repo
        $validate.ExitCode | Should -Be 0
        $warnings = @($validate.Data.issues | Where-Object { $_.Severity -eq 'warning' } | ForEach-Object { $_.Path })
        $warnings | Should -Contain 'playwright.accounts'
        $warnings | Should -Contain 'playwright.environments'
    }

    It 'blocks Playwright commands on versions that do not support the capability' {
        $configPath = Join-Path $script:Repo 'alm-config.psd1'
        $content = Get-Content -LiteralPath $configPath -Raw
        Set-Content -LiteralPath $configPath -Value ($content -replace "ref = 'main'", "ref = 'v1.37.1'") -NoNewline
        $blocked = Invoke-CliTest -Arguments @('playwright', 'show') -TargetPath $script:Repo
        $blocked.ExitCode | Should -Be 4
        $blocked.Envelope.errors[0].code | Should -Be 'feature_unsupported'
    }
}

Describe 'alm4d Dataverse requirement' {
    BeforeEach {
        $script:State = Join-Path $TestDrive ("state-" + [guid]::NewGuid().ToString('n'))
        $script:Repo = New-CliTestRepository
    }

    It 'shows and sets the Dataverse requirement' {
        $show = Invoke-CliTest -Arguments @('dataverse-requirement', 'show') -TargetPath $script:Repo
        $show.ExitCode | Should -Be 0
        $show.Data.requiresDataverse | Should -BeTrue
        $show.Data.display | Should -Be 'Yes'

        $invalid = Invoke-CliTest -Arguments @('dataverse-requirement', 'set', 'maybe', '--yes') -TargetPath $script:Repo
        $invalid.ExitCode | Should -Be 2
        $invalid.Envelope.errors[0].code | Should -Be 'invalid_boolean'

        $set = Invoke-CliTest -Arguments @('dataverse-requirement', 'set', 'no', '--yes') -TargetPath $script:Repo
        $set.ExitCode | Should -Be 0
        (Import-PowerShellDataFile -LiteralPath (Join-Path $script:Repo 'alm-config.psd1')).requiresDataverse | Should -BeFalse

        $disabled = Invoke-CliTest -Arguments @('dataverse-requirement', 'show') -TargetPath $script:Repo
        $disabled.ExitCode | Should -Be 0
        $disabled.Data.requiresDataverse | Should -BeFalse
        $disabled.Data.display | Should -Be 'No'
        $validate = Invoke-CliTest -Arguments @('config', 'validate') -TargetPath $script:Repo
        $validate.ExitCode | Should -Be 0
        $validate.Data.valid | Should -BeTrue

        $enable = Invoke-CliTest -Arguments @('dataverse-requirement', 'set', 'on', '--yes') -TargetPath $script:Repo
        $enable.ExitCode | Should -Be 0
        (Import-PowerShellDataFile -LiteralPath (Join-Path $script:Repo 'alm-config.psd1')).requiresDataverse | Should -BeTrue
    }

    It 'stages, validates and rejects invalid Dataverse requirement requests' {
        $missing = Invoke-CliTest -Arguments @('dataverse-requirement', 'set') -TargetPath $script:Repo
        $missing.ExitCode | Should -Be 2
        $missing.Envelope.errors[0].code | Should -Be 'missing_argument'

        $stage = Invoke-CliTest -Arguments @('dataverse-requirement', 'set', 'no', '--change-set', 'requirement-change') -TargetPath $script:Repo
        $stage.ExitCode | Should -Be 0
        $stage.Data.status | Should -Be 'staged'
        (Import-PowerShellDataFile -LiteralPath (Join-Path $script:Repo 'alm-config.psd1')).ContainsKey('requiresDataverse') | Should -BeFalse
        $plan = Invoke-CliTest -Arguments @('change-set', 'plan', 'requirement-change') -TargetPath $script:Repo
        $plan.ExitCode | Should -Be 0
        $plan.Data.status | Should -Be 'ready'
        $apply = Invoke-CliTest -Arguments @('apply', $plan.Data.planId, '--yes', '--local', $script:Repo) -NoTarget
        $apply.ExitCode | Should -Be 0 -Because $(if ($apply.Envelope.errors) { $apply.Envelope.errors[0].message } else { 'no error' })
        (Import-PowerShellDataFile -LiteralPath (Join-Path $script:Repo 'alm-config.psd1')).requiresDataverse | Should -BeFalse

        $configPath = Join-Path $script:Repo 'alm-config.psd1'
        Set-Content -LiteralPath $configPath -Value "@{ requiresDataverse = 'no'; provider = 'GitHub'; repository = 'acme/shared'; ref = 'main' }"
        $invalid = Invoke-CliTest -Arguments @('dataverse-requirement', 'show') -TargetPath $script:Repo
        $invalid.ExitCode | Should -Be 2
        $invalid.Envelope.errors[0].code | Should -Be 'config_invalid'
    }

    It 'blocks Dataverse requirement commands on versions that do not support them' {
        $configPath = Join-Path $script:Repo 'alm-config.psd1'
        $content = Get-Content -LiteralPath $configPath -Raw
        Set-Content -LiteralPath $configPath -Value ($content -replace "ref = 'main'", "ref = 'v1.37.1'") -NoNewline
        $blocked = Invoke-CliTest -Arguments @('dataverse-requirement', 'set', 'no', '--yes') -TargetPath $script:Repo
        $blocked.ExitCode | Should -Be 4
        $blocked.Envelope.errors[0].code | Should -Be 'feature_unsupported'
        $show = Invoke-CliTest -Arguments @('dataverse-requirement', 'show') -TargetPath $script:Repo
        $show.ExitCode | Should -Be 4
        $show.Envelope.errors[0].code | Should -Be 'feature_unsupported'
    }
}
