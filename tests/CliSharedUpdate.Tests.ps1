[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Test fixtures create isolated temporary repositories under the test drive.')]
param()

BeforeAll {
    $script:repoRoot = Split-Path $PSScriptRoot -Parent
    $env:ALM4D_CLI_TESTING = '1'
    Import-Module (Join-Path $script:repoRoot 'cli/Alm4Dataverse.Cli.psd1') -Force
    $script:moduleName = 'Alm4Dataverse.Cli'

    function Add-SharedUpdateGitConfig {
        param([string]$Path, [string]$ActualUrl, [string]$InsteadOf)
        Add-Content -LiteralPath $Path -Value @"
[url "$ActualUrl"]
    insteadOf = $InsteadOf
"@
    }

    function New-SharedUpdateFixture {
        param(
            [string]$Provider = 'GitHub',
            [string]$SharedRepository = 'acme/shared',
            [string]$UpstreamRepository = 'ALM4Dataverse/ALM4Dataverse',
            [string]$Branch = 'main'
        )
        $root = Join-Path $TestDrive ("shared-update-" + [guid]::NewGuid().ToString('n'))
        $null = New-Item -ItemType Directory -Path $root -Force
        $upstreamBare = Join-Path $root 'upstream.git'
        $sharedBare = Join-Path $root 'shared.git'
        $upstreamWork = Join-Path $root 'upstream-work'
        $sharedWork = Join-Path $root 'shared-work'
        $appRepo = Join-Path $root 'app'
        $gitConfig = Join-Path $root 'gitconfig'
        Set-Content -LiteralPath $gitConfig -Value "[credential]`n    helper = `n" -NoNewline
        $env:GIT_CONFIG_GLOBAL = $gitConfig
        $script:ActiveGitConfig = $gitConfig

        & git init --bare --quiet $upstreamBare | Out-Null
        & git init --bare --quiet $sharedBare | Out-Null
        & git init --quiet --initial-branch=$Branch $upstreamWork | Out-Null
        & git -C $upstreamWork config user.name 'Fixture'
        & git -C $upstreamWork config user.email 'fixture@example.invalid'
        & git -C $upstreamWork config commit.gpgsign false
        Set-Content -LiteralPath (Join-Path $upstreamWork 'shared.txt') -Value 'base' -NoNewline
        & git -C $upstreamWork add shared.txt | Out-Null
        & git -C $upstreamWork commit --quiet -m 'Base' | Out-Null
        & git -C $upstreamWork remote add origin $upstreamBare | Out-Null
        & git -C $upstreamWork push --quiet -u origin $Branch | Out-Null
        & git -C $upstreamWork push --quiet $sharedBare $Branch | Out-Null
        $baseCommit = (& git -C $upstreamWork rev-parse HEAD).Trim()

        & git clone --quiet $sharedBare $sharedWork | Out-Null
        & git -C $sharedWork config user.name 'Fixture'
        & git -C $sharedWork config user.email 'fixture@example.invalid'
        & git -C $sharedWork config commit.gpgsign false
        & git -C $sharedWork checkout --quiet $Branch | Out-Null

        Add-SharedUpdateGitConfig -Path $gitConfig -ActualUrl ([Uri]::new($upstreamBare).AbsoluteUri) -InsteadOf "https://github.com/$UpstreamRepository.git"
        if ($Provider -eq 'GitHub') {
            $sharedUrl = "https://github.com/$SharedRepository.git"
        }
        else {
            $sharedUrl = "https://dev.azure.com/acme/MyProject/_git/$SharedRepository"
        }
        Add-SharedUpdateGitConfig -Path $gitConfig -ActualUrl ([Uri]::new($sharedBare).AbsoluteUri) -InsteadOf $sharedUrl

        $null = New-Item -ItemType Directory -Path $appRepo -Force
        $config = @"
@{
    provider = '$Provider'
    repository = '$SharedRepository'
    ref = '$Branch'
    branches = @{}
    solutions = @()
}
"@
        [System.IO.File]::WriteAllText((Join-Path $appRepo 'alm-config.psd1'), $config)
        $null = New-Item -ItemType Directory -Path (Join-Path $appRepo '.github/workflows') -Force
        Set-Content -LiteralPath (Join-Path $appRepo '.github/workflows/BUILD.yml') -Value '# generated fixture' -NoNewline
        & git -C $appRepo init --quiet --initial-branch=$Branch | Out-Null
        & git -C $appRepo config user.name 'Fixture'
        & git -C $appRepo config user.email 'fixture@example.invalid'
        & git -C $appRepo config commit.gpgsign false
        & git -C $appRepo add alm-config.psd1 .github/workflows/BUILD.yml | Out-Null
        & git -C $appRepo commit --quiet -m 'Application fixture' | Out-Null
        $appRemote = if ($Provider -eq 'GitHub') { 'https://github.com/acme/app.git' } else { 'https://dev.azure.com/acme/MyProject/_git/app' }
        & git -C $appRepo remote add origin $appRemote | Out-Null

        return [pscustomobject]@{
            Root          = $root
            UpstreamBare  = $upstreamBare
            SharedBare    = $sharedBare
            UpstreamWork  = $upstreamWork
            SharedWork    = $sharedWork
            AppRepo       = $appRepo
            BaseCommit    = $baseCommit
            Branch        = $Branch
            UpstreamRepo  = $UpstreamRepository
            SharedRepo    = $SharedRepository
            Provider      = $Provider
        }
    }

    function Add-SharedUpdateCommit {
        param(
            [Parameter(Mandatory)][string]$WorkPath,
            [Parameter(Mandatory)][string]$FileName,
            [Parameter(Mandatory)][string]$Content,
            [string]$Message = 'Update',
            [string]$PushTo = ''
        )
        Set-Content -LiteralPath (Join-Path $WorkPath $FileName) -Value $Content -NoNewline
        & git -C $WorkPath add -- $FileName | Out-Null
        & git -C $WorkPath commit --quiet -m $Message | Out-Null
        if ($PushTo) { & git -C $WorkPath push --quiet $PushTo HEAD | Out-Null }
        return (& git -C $WorkPath rev-parse HEAD).Trim()
    }

    function Invoke-SharedUpdateCli {
        param(
            [string[]]$Arguments,
            [string]$StateDir = $script:State,
            [string]$TargetPath = '',
            [switch]$NoTarget,
            [switch]$Human
        )
        $cliArgs = @($Arguments)
        if (-not $NoTarget -and $TargetPath) { $cliArgs += @('--local', $TargetPath) }
        if (-not $Human) { $cliArgs += @('--output', 'json') }
        $result = Invoke-Alm4dCli -Arguments $cliArgs -StateDir $StateDir
        $envelope = $result.Envelope
        if ($envelope -is [hashtable]) { $envelope = [pscustomobject]$envelope }
        return [pscustomobject]@{ ExitCode = $result.ExitCode; Output = $result.Output; Envelope = $envelope; Data = $envelope.data }
    }
}

Describe 'alm4d shared update' {
    BeforeEach {
        $script:OriginalGitConfigGlobal = $env:GIT_CONFIG_GLOBAL
        $script:OriginalGhToken = $env:GH_TOKEN
        $script:OriginalAzDoToken = $env:AZURE_DEVOPS_EXT_PAT
        $script:OriginalGitTerminalPrompt = $env:GIT_TERMINAL_PROMPT
        $env:GH_TOKEN = 'fixture-github-token'
        $env:AZURE_DEVOPS_EXT_PAT = 'fixture-azdo-pat'
        $env:GIT_TERMINAL_PROMPT = '0'
        $script:State = Join-Path $TestDrive ("state-" + [guid]::NewGuid().ToString('n'))
        $script:ActiveGitConfig = ''
    }

    AfterEach {
        $env:GIT_CONFIG_GLOBAL = $script:OriginalGitConfigGlobal
        $env:GH_TOKEN = $script:OriginalGhToken
        $env:AZURE_DEVOPS_EXT_PAT = $script:OriginalAzDoToken
        $env:GIT_TERMINAL_PROMPT = $script:OriginalGitTerminalPrompt
    }

Describe 'alm4d shared update planning and apply' {
    It 'plans and applies a fast-forward for a GitHub fork without changing application files' {
        $fixture = New-SharedUpdateFixture
        $appConfigBefore = Get-Content -LiteralPath (Join-Path $fixture.AppRepo 'alm-config.psd1') -Raw
        $workflowBefore = Get-Content -LiteralPath (Join-Path $fixture.AppRepo '.github/workflows/BUILD.yml') -Raw
        $appHeadBefore = (& git -C $fixture.AppRepo rev-parse HEAD).Trim()
        $targetCommit = Add-SharedUpdateCommit -WorkPath $fixture.UpstreamWork -FileName 'new.txt' -Content 'new' -Message 'Upstream update' -PushTo 'origin'

        $stage = Invoke-SharedUpdateCli -Arguments @('shared', 'update', '--strategy', 'fast-forward', '--change-set', 'ff-update') -TargetPath $fixture.AppRepo
        $stage.ExitCode | Should -Be 0 -Because $(if ($stage.Envelope.errors) { $stage.Envelope.errors[0].message } else { 'no error' })
        $plan = Invoke-SharedUpdateCli -Arguments @('change-set', 'plan', 'ff-update') -TargetPath $fixture.AppRepo
        $plan.ExitCode | Should -Be 0 -Because $(if ($plan.Envelope.errors) { $plan.Envelope.errors[0].message } else { 'no error' })
        $plan.Data.status | Should -Be 'ready'
        $action = @($plan.Data.actions)[0]
        $action.type | Should -Be 'shared.repository.update'
        $action.payload.sharedRepository | Should -Be 'acme/shared'
        $action.payload.branch | Should -Be 'main'
        $action.payload.currentCommit | Should -Be $fixture.BaseCommit
        $action.payload.targetCommit | Should -Be $targetCommit
        $action.payload.upstreamRepository | Should -Be 'ALM4Dataverse/ALM4Dataverse'
        $action.payload.upstreamRef | Should -Be 'main'
        $action.payload.strategy | Should -Be 'fast-forward'
        $action.payload.backup | Should -BeFalse
        $action.summary | Should -Match ([regex]::Escape($fixture.BaseCommit))
        $action.summary | Should -Match ([regex]::Escape($targetCommit))
        $action.summary | Should -Match 'fast-forward'
        $action.summary | Should -Match 'backup: none'
        (& git -C $fixture.SharedBare rev-parse 'refs/heads/main').Trim() | Should -Be $fixture.BaseCommit

        $shown = Invoke-SharedUpdateCli -Arguments @('plan', 'show', $plan.Data.planId) -NoTarget -Human
        $shown.ExitCode | Should -Be 0
        ($shown.Output -join "`n") | Should -Match "acme/shared"
        ($shown.Output -join "`n") | Should -Match "branch 'main'"

        $noConfirm = Invoke-SharedUpdateCli -Arguments @('apply', $plan.Data.planId) -NoTarget
        $noConfirm.ExitCode | Should -Be 6
        $noConfirm.Envelope.errors[0].code | Should -Be 'confirmation_required'
        (& git -C $fixture.SharedBare rev-parse 'refs/heads/main').Trim() | Should -Be $fixture.BaseCommit

        $applied = Invoke-SharedUpdateCli -Arguments @('apply', $plan.Data.planId, '--yes') -NoTarget
        $applied.ExitCode | Should -Be 0 -Because $(if ($applied.Envelope.errors) { $applied.Envelope.errors[0].message } else { 'no error' })
        $applied.Envelope.status | Should -Be 'succeeded'
        $applied.Data.actions[0].details.SharedRepository | Should -Be 'acme/shared'
        $applied.Data.actions[0].details.TargetCommit | Should -Be $targetCommit
        $applied.Data.actions[0].details.BackupCreated | Should -BeFalse
        (& git -C $fixture.SharedBare rev-parse 'refs/heads/main').Trim() | Should -Be $targetCommit
        @(& git -C $fixture.SharedBare for-each-ref --format='%(refname)' refs/heads) | Should -Be @('refs/heads/main')
        (Get-Content -LiteralPath (Join-Path $fixture.AppRepo 'alm-config.psd1') -Raw) | Should -BeExactly $appConfigBefore
        (Get-Content -LiteralPath (Join-Path $fixture.AppRepo '.github/workflows/BUILD.yml') -Raw) | Should -BeExactly $workflowBefore
        (& git -C $fixture.AppRepo rev-parse HEAD).Trim() | Should -Be $appHeadBefore
        @(& git -C $fixture.AppRepo status --porcelain) | Should -Be @()
    }

    It 'applies a single confirmed update with --yes' {
        $fixture = New-SharedUpdateFixture
        $targetCommit = Add-SharedUpdateCommit -WorkPath $fixture.UpstreamWork -FileName 'new.txt' -Content 'new' -Message 'Upstream update' -PushTo 'origin'
        $applied = Invoke-SharedUpdateCli -Arguments @('shared', 'update', '--strategy', 'fast-forward', '--yes') -TargetPath $fixture.AppRepo
        $applied.ExitCode | Should -Be 0 -Because $(if ($applied.Envelope.errors) { $applied.Envelope.errors[0].message } else { 'no error' })
        $applied.Envelope.status | Should -Be 'succeeded'
        $applied.Data.actions[0].details.Changed | Should -BeTrue
        (& git -C $fixture.SharedBare rev-parse 'refs/heads/main').Trim() | Should -Be $targetCommit
    }

    It 'reports up-to-date and ahead shared branches without changing history' {
        $fixture = New-SharedUpdateFixture
        $upToDate = Invoke-SharedUpdateCli -Arguments @('shared', 'update', '--strategy', 'fast-forward', '--yes') -TargetPath $fixture.AppRepo
        $upToDate.ExitCode | Should -Be 0 -Because $(if ($upToDate.Envelope.errors) { $upToDate.Envelope.errors[0].message } else { 'no error' })
        $upToDate.Envelope.status | Should -Be 'succeeded'
        $upToDate.Data.actions[0].summary | Should -Match 'already up to date'
        $upToDate.Data.actions[0].details.Changed | Should -BeFalse
        (& git -C $fixture.SharedBare rev-parse 'refs/heads/main').Trim() | Should -Be $fixture.BaseCommit

        $aheadCommit = Add-SharedUpdateCommit -WorkPath $fixture.SharedWork -FileName 'local.txt' -Content 'local' -Message 'Shared-only commit' -PushTo 'origin'
        $ahead = Invoke-SharedUpdateCli -Arguments @('shared', 'update', '--strategy', 'fast-forward', '--yes') -TargetPath $fixture.AppRepo
        $ahead.ExitCode | Should -Be 0 -Because $(if ($ahead.Envelope.errors) { $ahead.Envelope.errors[0].message } else { 'no error' })
        $ahead.Envelope.status | Should -Be 'succeeded'
        $ahead.Data.actions[0].summary | Should -Match 'ahead'
        $ahead.Data.actions[0].details.Changed | Should -BeFalse
        (& git -C $fixture.SharedBare rev-parse 'refs/heads/main').Trim() | Should -Be $aheadCommit
    }

    It 'refuses a diverged shared branch with a non-retryable error' {
        $fixture = New-SharedUpdateFixture
        $null = Add-SharedUpdateCommit -WorkPath $fixture.UpstreamWork -FileName 'upstream.txt' -Content 'upstream' -Message 'Upstream change' -PushTo 'origin'
        $sharedCommit = Add-SharedUpdateCommit -WorkPath $fixture.SharedWork -FileName 'shared.txt' -Content 'shared' -Message 'Shared change' -PushTo 'origin'
        $result = Invoke-SharedUpdateCli -Arguments @('shared', 'update', '--strategy', 'fast-forward', '--yes') -TargetPath $fixture.AppRepo
        $result.ExitCode | Should -Be 4
        $result.Envelope.errors[0].code | Should -Be 'shared_update_diverged'
        $result.Envelope.errors[0].retryable | Should -BeFalse
        $result.Envelope.errors[0].message | Should -Match 'diverged'
        $result.Envelope.errors[0].hint | Should -Match 'pull request'
        $result.Envelope.errors[0].hint | Should -Match 'Rebase|Reset'
        (& git -C $fixture.SharedBare rev-parse 'refs/heads/main').Trim() | Should -Be $sharedCommit
    }

    It 'rejects a stale plan when the shared branch or upstream moved after planning' {
        $fixture = New-SharedUpdateFixture
        $null = Add-SharedUpdateCommit -WorkPath $fixture.UpstreamWork -FileName 'new.txt' -Content 'new' -Message 'Upstream update' -PushTo 'origin'
        $null = Invoke-SharedUpdateCli -Arguments @('shared', 'update', '--strategy', 'fast-forward', '--change-set', 'stale-shared') -TargetPath $fixture.AppRepo
        $plan = Invoke-SharedUpdateCli -Arguments @('change-set', 'plan', 'stale-shared') -TargetPath $fixture.AppRepo
        $sharedMove = Add-SharedUpdateCommit -WorkPath $fixture.SharedWork -FileName 'moved.txt' -Content 'moved' -Message 'Move shared' -PushTo 'origin'
        $stale = Invoke-SharedUpdateCli -Arguments @('apply', $plan.Data.planId, '--yes') -NoTarget
        $stale.ExitCode | Should -Be 4
        $stale.Envelope.errors[0].code | Should -Be 'plan_stale'
        (& git -C $fixture.SharedBare rev-parse 'refs/heads/main').Trim() | Should -Be $sharedMove

        $fixture2 = New-SharedUpdateFixture
        $null = Add-SharedUpdateCommit -WorkPath $fixture2.UpstreamWork -FileName 'new.txt' -Content 'new' -Message 'Upstream update' -PushTo 'origin'
        $null = Invoke-SharedUpdateCli -Arguments @('shared', 'update', '--strategy', 'fast-forward', '--change-set', 'stale-upstream') -TargetPath $fixture2.AppRepo
        $plan2 = Invoke-SharedUpdateCli -Arguments @('change-set', 'plan', 'stale-upstream') -TargetPath $fixture2.AppRepo
        $null = Add-SharedUpdateCommit -WorkPath $fixture2.UpstreamWork -FileName 'newer.txt' -Content 'newer' -Message 'Newer upstream update' -PushTo 'origin'
        $staleUpstream = Invoke-SharedUpdateCli -Arguments @('apply', $plan2.Data.planId, '--yes') -NoTarget
        $staleUpstream.ExitCode | Should -Be 4
        $staleUpstream.Envelope.errors[0].code | Should -Be 'plan_stale'
        (& git -C $fixture2.SharedBare rev-parse 'refs/heads/main').Trim() | Should -Be $fixture2.BaseCommit
    }

    It 'uses explicit upstream repository and release tag options' {
        $fixture = New-SharedUpdateFixture -UpstreamRepository 'org/fork'
        $tagCommit = Add-SharedUpdateCommit -WorkPath $fixture.UpstreamWork -FileName 'tagged.txt' -Content 'tagged' -Message 'Tagged release'
        & git -C $fixture.UpstreamWork tag 'v1.2.3' | Out-Null
        & git -C $fixture.UpstreamWork push --quiet origin main | Out-Null
        & git -C $fixture.UpstreamWork push --quiet origin 'v1.2.3' | Out-Null
        $result = Invoke-SharedUpdateCli -Arguments @('shared', 'update', '--strategy', 'fast-forward', '--upstream-github', 'org/fork', '--upstream-ref', 'v1.2.3', '--change-set', 'tag-update') -TargetPath $fixture.AppRepo
        $result.ExitCode | Should -Be 0 -Because $(if ($result.Envelope.errors) { $result.Envelope.errors[0].message } else { 'no error' })
        $plan = Invoke-SharedUpdateCli -Arguments @('change-set', 'plan', 'tag-update') -TargetPath $fixture.AppRepo
        $plan.ExitCode | Should -Be 0
        $plan.Data.actions[0].payload.upstreamRepository | Should -Be 'org/fork'
        $plan.Data.actions[0].payload.upstreamRef | Should -Be 'v1.2.3'
        $plan.Data.actions[0].payload.targetCommit | Should -Be $tagCommit
        $apply = Invoke-SharedUpdateCli -Arguments @('apply', $plan.Data.planId, '--yes') -NoTarget
        $apply.ExitCode | Should -Be 0
        (& git -C $fixture.SharedBare rev-parse 'refs/heads/main').Trim() | Should -Be $tagCommit
    }

    It 'updates an Azure Repos shared copy' {
        $fixture = New-SharedUpdateFixture -Provider 'azDO' -SharedRepository 'shared'
        $targetCommit = Add-SharedUpdateCommit -WorkPath $fixture.UpstreamWork -FileName 'azure.txt' -Content 'azure' -Message 'Azure update' -PushTo 'origin'
        $result = Invoke-SharedUpdateCli -Arguments @('shared', 'update', '--strategy', 'fast-forward', '--yes') -TargetPath $fixture.AppRepo
        $result.ExitCode | Should -Be 0 -Because $(if ($result.Envelope.errors) { $result.Envelope.errors[0].message } else { 'no error' })
        $result.Envelope.status | Should -Be 'succeeded'
        $result.Data.actions[0].details.SharedProvider | Should -Be 'azDO'
        (& git -C $fixture.SharedBare rev-parse 'refs/heads/main').Trim() | Should -Be $targetCommit
    }

    It 'keeps unsupported strategies, backup requests and history backup plans blocked' {
        foreach ($case in @(
                @{ Name = 'rebase'; Args = @('shared', 'update', '--strategy', 'rebase', '--yes'); Pattern = 'rebase.*not implemented' },
                @{ Name = 'reset'; Args = @('shared', 'update', '--strategy', 'reset', '--yes'); Pattern = 'reset.*not implemented' },
                @{ Name = 'backup'; Args = @('shared', 'update', '--strategy', 'fast-forward', '--backup', 'on', '--yes'); Pattern = 'does not rewrite history' },
                @{ Name = 'history-backup'; Args = @('shared', 'history', 'backup', '--branch', 'main', '--yes'); Pattern = 'not implemented' }
            )) {
            $fixture = New-SharedUpdateFixture
            $null = Add-SharedUpdateCommit -WorkPath $fixture.UpstreamWork -FileName 'new.txt' -Content 'new' -Message 'Upstream update' -PushTo 'origin'
            $result = Invoke-SharedUpdateCli -Arguments $case.Args -TargetPath $fixture.AppRepo
            $result.ExitCode | Should -Be 4 -Because $case.Name
            $result.Envelope.status | Should -Be 'blocked' -Because $case.Name
            ($result.Data.blockers -join '; ') | Should -Match $case.Pattern -Because $case.Name
            (& git -C $fixture.SharedBare rev-parse 'refs/heads/main').Trim() | Should -Be $fixture.BaseCommit -Because $case.Name
        }

        $direct = New-SharedUpdateFixture -SharedRepository 'ALM4Dataverse/ALM4Dataverse'
        $blocked = Invoke-SharedUpdateCli -Arguments @('shared', 'update', '--strategy', 'fast-forward', '--yes') -TargetPath $direct.AppRepo
        $blocked.ExitCode | Should -Be 4
        $blocked.Envelope.status | Should -Be 'blocked'
        ($blocked.Data.blockers -join '; ') | Should -Match 'upstream repository itself'
    }

    It 'rejects invalid strategy and upstream option values' {
        $fixture = New-SharedUpdateFixture
        $strategy = Invoke-SharedUpdateCli -Arguments @('shared', 'update', '--strategy', 'mystery', '--yes') -TargetPath $fixture.AppRepo
        $strategy.ExitCode | Should -Be 2
        $strategy.Envelope.errors[0].code | Should -Be 'invalid_value'
        $upstream = Invoke-SharedUpdateCli -Arguments @('shared', 'update', '--upstream-github', 'not-a-repository', '--yes') -TargetPath $fixture.AppRepo
        $upstream.ExitCode | Should -Be 2
        $upstream.Envelope.errors[0].code | Should -Be 'invalid_value'
    }

    It 'reports partial failure with the normal apply contract and resumes safely when the push fails' {
        $fixture = New-SharedUpdateFixture
        $targetCommit = Add-SharedUpdateCommit -WorkPath $fixture.UpstreamWork -FileName 'new.txt' -Content 'new' -Message 'Upstream update' -PushTo 'origin'
        $null = Invoke-SharedUpdateCli -Arguments @('shared', 'update', '--strategy', 'fast-forward', '--change-set', 'push-fail') -TargetPath $fixture.AppRepo
        $plan = Invoke-SharedUpdateCli -Arguments @('change-set', 'plan', 'push-fail') -TargetPath $fixture.AppRepo
        $plan.ExitCode | Should -Be 0
        $hookPath = Join-Path $fixture.SharedBare 'hooks/pre-receive'
        Set-Content -LiteralPath $hookPath -Value "#!/bin/sh`necho rejected >&2`nexit 1`n" -NoNewline
        if (-not $IsWindows) { & chmod +x $hookPath }
        $failed = Invoke-SharedUpdateCli -Arguments @('apply', $plan.Data.planId, '--yes') -NoTarget
        $failed.ExitCode | Should -Be 5
        $failed.Envelope.status | Should -Be 'partial'
        $failed.Data.actions[0].status | Should -Be 'failed'
        $failed.Data.actions[0].retryable | Should -BeTrue
        (& git -C $fixture.SharedBare rev-parse 'refs/heads/main').Trim() | Should -Be $fixture.BaseCommit

        Remove-Item -LiteralPath $hookPath -Force
        $resumed = Invoke-SharedUpdateCli -Arguments @('apply', $plan.Data.planId, '--yes', '--resume') -NoTarget
        $resumed.ExitCode | Should -Be 0 -Because $(if ($resumed.Envelope.errors) { $resumed.Envelope.errors[0].message } else { 'no error' })
        $resumed.Envelope.status | Should -Be 'succeeded'
        (& git -C $fixture.SharedBare rev-parse 'refs/heads/main').Trim() | Should -Be $targetCommit
    }
}

Describe 'alm4d shared update authentication' {
    It 'marks unconfirmed shared update outcomes as non-retryable errors' {
        InModuleScope $script:moduleName {
            $failure = ConvertTo-Alm4dErrorEnvelope -Command 'apply' -Code 'shared_update_unconfirmed' -Message 'Could not confirm the shared update.' -Hint 'Inspect the branch before retrying.' -ExitCode 4 -Details @{ unconfirmed = $true }
            $failure.ExitCode | Should -Be 4
            $failure.Envelope.errors[0].code | Should -Be 'shared_update_unconfirmed'
            $failure.Envelope.errors[0].retryable | Should -BeFalse
        }
    }

    It 'writes host-scoped headers for GitHub and Azure DevOps together and clears both' {
        InModuleScope $script:moduleName {
            $repoPath = Join-Path $TestDrive ("auth-repo-" + [guid]::NewGuid().ToString('n'))
            $null = New-Item -ItemType Directory -Path (Join-Path $repoPath '.git') -Force
            $env:GH_TOKEN = 'fixture-github-token'
            $env:AZURE_DEVOPS_EXT_PAT = 'fixture-azdo-pat'
            Set-Alm4dGitAuthentication -RepositoryPath $repoPath -Provider 'azDO'
            Set-Alm4dGitAuthentication -RepositoryPath $repoPath -Provider 'GitHub'
            $configText = Get-Content -LiteralPath (Join-Path $repoPath '.git/config') -Raw
            $githubBasic = [Convert]::ToBase64String([Text.Encoding]::ASCII.GetBytes('x-access-token:fixture-github-token'))
            $azdoBasic = [Convert]::ToBase64String([Text.Encoding]::ASCII.GetBytes(':fixture-azdo-pat'))
            $configText | Should -Match ([regex]::Escape('[http "https://github.com/"]'))
            $configText | Should -Match ([regex]::Escape("AUTHORIZATION: basic $githubBasic"))
            $configText | Should -Match ([regex]::Escape('[http "https://dev.azure.com/"]'))
            $configText | Should -Match ([regex]::Escape("AUTHORIZATION: basic $azdoBasic"))
            Clear-Alm4dGitAuthentication -RepositoryPath $repoPath
            $cleared = Get-Content -LiteralPath (Join-Path $repoPath '.git/config') -Raw
            $cleared | Should -Not -Match 'AUTHORIZATION: basic'
            $cleared | Should -Not -Match 'https://github\.com/'
            $cleared | Should -Not -Match 'https://dev\.azure\.com/'
            Remove-Item -LiteralPath $repoPath -Recurse -Force -ErrorAction SilentlyContinue
        }
    }
}
}

Describe 'alm4d shared upstream release selection' {
    It 'orders release versions with stable releases above prereleases' {
        InModuleScope $script:moduleName {
            $stable = ConvertTo-Alm4dUpstreamReleaseVersion -Tag 'v1.2.0'
            $beta2 = ConvertTo-Alm4dUpstreamReleaseVersion -Tag 'v1.2.1-beta.2'
            $beta10 = ConvertTo-Alm4dUpstreamReleaseVersion -Tag 'v1.2.1-beta.10'
            $left = [pscustomobject]@{ Version = $beta2.Version; PreReleaseLabel = $beta2.PreReleaseLabel }
            $right = [pscustomobject]@{ Version = $beta10.Version; PreReleaseLabel = $beta10.PreReleaseLabel }
            (Compare-Alm4dUpstreamReleaseVersion -Left $right -Right $left) | Should -BeGreaterThan 0
            $stableRelease = [pscustomobject]@{ Version = $stable.Version; PreReleaseLabel = $stable.PreReleaseLabel }
            (Compare-Alm4dUpstreamReleaseVersion -Left $stableRelease -Right $right) | Should -BeLessThan 0
            ConvertTo-Alm4dUpstreamReleaseVersion -Tag 'not-a-release' | Should -BeNullOrEmpty
        }
    }

    It 'rejects release tags with numeric parts too large for a .NET version' {
        InModuleScope $script:moduleName {
            ConvertTo-Alm4dUpstreamReleaseVersion -Tag 'v99999999999.1.1' | Should -BeNullOrEmpty
            (ConvertTo-Alm4dUpstreamReleaseVersion -Tag 'v2147483647.1.1').Version | Should -Be ([version]::new(2147483647, 1, 1, 0))
        }
    }

    It 'normalizes an owner/repository.git upstream name once' {
        InModuleScope $script:moduleName {
            ConvertTo-Alm4dSharedGitHubRepositoryName -Value 'contoso/upstream.git' | Should -Be 'contoso/upstream'
            ConvertTo-Alm4dSharedGitHubRepositoryName -Value ' contoso/upstream ' | Should -Be 'contoso/upstream'
            ConvertTo-Alm4dSharedGitHubRepositoryName -Value '' | Should -Be ''
            ConvertTo-Alm4dSharedGitHubRepositoryName -Value 'not a repository' | Should -Be 'not a repository'
            Resolve-Alm4dSharedUpstreamRepository -Options @{ 'upstream-github' = 'contoso/upstream.git' } | Should -Be 'contoso/upstream'
        }
    }

    It 'pages through every upstream release page' {
        InModuleScope $script:moduleName {
            Mock Get-Alm4dUpstreamGitHubToken { '' }
            $script:releasePages = @{
                'https://api.github.com/repos/contoso/upstream/releases?per_page=100&page=1' = @(
                    0..99 | ForEach-Object {
                        [ordered]@{ tag_name = "v1.0.$_"; draft = $false; prerelease = $false; published_at = ''; html_url = '' }
                    }
                )
                'https://api.github.com/repos/contoso/upstream/releases?per_page=100&page=2' = @(
                    [ordered]@{ tag_name = 'v2.0.0'; draft = $false; prerelease = $false; published_at = ''; html_url = '' }
                )
            }
            Mock Invoke-Alm4dHttpJson { $script:releasePages[$Uri] }

            $listing = Get-Alm4dSharedUpstreamReleases -UpstreamRepository 'contoso/upstream'

            @($listing.Releases).Count | Should -Be 101
            $listing.LatestStable | Should -Be 'v2.0.0'
            Should -Invoke Invoke-Alm4dHttpJson -Times 1 -Exactly -ParameterFilter { $Uri -like '*page=2' }
        }
    }

    It 'resolves latest to the newest stable published release' {
        InModuleScope $script:moduleName {
            Mock Get-Alm4dSharedUpstreamReleases {
                [pscustomobject]@{ Releases = @(); LatestStable = 'v1.4.0' }
            }
            $resolved = Resolve-Alm4dSharedUpstreamRef -Options @{ 'upstream-ref' = 'latest' } -UpstreamRepository 'contoso/upstream' -DefaultRef 'main'
            $resolved | Should -Be 'v1.4.0'
            Mock Get-Alm4dSharedUpstreamReleases {
                [pscustomobject]@{ Releases = @(); LatestStable = '' }
            }
            { Resolve-Alm4dSharedUpstreamRef -Options @{ 'upstream-ref' = 'latest' } -UpstreamRepository 'contoso/upstream' -DefaultRef 'main' } | Should -Throw '*no stable published release*'
        }
    }

    It 'uses UPSTREAM_REPOSITORY for upstream detection when no option is passed' {
        InModuleScope $script:moduleName {
            $original = $env:UPSTREAM_REPOSITORY
            try {
                $env:UPSTREAM_REPOSITORY = 'contoso/environment-upstream'
                Resolve-Alm4dSharedUpstreamRepository -Options @{} | Should -Be 'contoso/environment-upstream'
            }
            finally { $env:UPSTREAM_REPOSITORY = $original }
        }
    }

    It 'uses the normal GitHub token for an upstream-only operation when no upstream read token is set' {
        InModuleScope $script:moduleName {
            $repoPath = Join-Path $TestDrive ("auth-upstream-only-" + [guid]::NewGuid().ToString('n'))
            $null = New-Item -ItemType Directory -Path (Join-Path $repoPath '.git') -Force
            $originalUpstream = $env:UPSTREAM_READ_TOKEN
            try {
                $env:GH_TOKEN = 'fixture-github-token'
                $env:UPSTREAM_READ_TOKEN = ''
                Set-Alm4dSharedWorkRepositoryGitAuthentication -RepositoryPath $repoPath -UpstreamRepository 'contoso/private-upstream'
                $configText = Get-Content -LiteralPath (Join-Path $repoPath '.git/config') -Raw
                $githubBasic = [Convert]::ToBase64String([Text.Encoding]::ASCII.GetBytes('x-access-token:fixture-github-token'))
                $configText | Should -Match ([regex]::Escape('[http "https://github.com/"]'))
                $configText | Should -Match ([regex]::Escape("AUTHORIZATION: basic $githubBasic"))
            }
            finally {
                $env:UPSTREAM_READ_TOKEN = $originalUpstream
                Remove-Item -LiteralPath $repoPath -Recurse -Force -ErrorAction SilentlyContinue
            }
        }
    }

    It 'keeps upstream read token separate from the fork token for a same-host GitHub upstream' {
        InModuleScope $script:moduleName {
            $repoPath = Join-Path $TestDrive ("auth-shared-" + [guid]::NewGuid().ToString('n'))
            $null = New-Item -ItemType Directory -Path (Join-Path $repoPath '.git') -Force
            $originalUpstream = $env:UPSTREAM_READ_TOKEN
            try {
                $env:GH_TOKEN = 'fixture-github-token'
                $env:UPSTREAM_READ_TOKEN = 'fixture-upstream-token'
                Set-Alm4dSharedWorkRepositoryGitAuthentication -RepositoryPath $repoPath -SharedProvider 'GitHub' -SharedRepositoryUrl 'https://github.com/acme/shared.git' -UpstreamRepository 'contoso/private-upstream'
                $configText = Get-Content -LiteralPath (Join-Path $repoPath '.git/config') -Raw
                $sharedBasic = [Convert]::ToBase64String([Text.Encoding]::ASCII.GetBytes('x-access-token:fixture-github-token'))
                $upstreamBasic = [Convert]::ToBase64String([Text.Encoding]::ASCII.GetBytes('x-access-token:fixture-upstream-token'))
                $configText | Should -Match ([regex]::Escape('https://github.com/acme/shared.git'))
                $configText | Should -Match ([regex]::Escape("AUTHORIZATION: basic $sharedBasic"))
                $configText | Should -Match ([regex]::Escape('https://github.com/contoso/private-upstream.git'))
                $configText | Should -Match ([regex]::Escape("AUTHORIZATION: basic $upstreamBasic"))
            }
            finally {
                $env:UPSTREAM_READ_TOKEN = $originalUpstream
                Remove-Item -LiteralPath $repoPath -Recurse -Force -ErrorAction SilentlyContinue
            }
        }
    }
}

Describe 'alm4d shared upstream ref fallback' {
    It 'resolves a fetched upstream <Kind> when the direct fetch by name fails' -ForEach @(
        @{ Kind = 'branch'; Ref = 'release'; ResolvedCandidate = 'refs/remotes/upstream/release^{commit}' }
        @{ Kind = 'tag'; Ref = 'v1.2.3'; ResolvedCandidate = 'refs/tags/v1.2.3^{commit}' }
    ) {
        InModuleScope $script:moduleName -Parameters @{ Ref = $Ref; ResolvedCandidate = $ResolvedCandidate } {
            param($Ref, $ResolvedCandidate)

            $script:fallbackRef = $Ref
            $script:fallbackResolvedCandidate = $ResolvedCandidate
            $script:fallbackWorkRoot = Join-Path ([System.IO.Path]::GetTempPath()) ("alm4d-fallback-" + [guid]::NewGuid().ToString('n'))
            $null = New-Item -ItemType Directory -Path $script:fallbackWorkRoot -Force
            try {
                Mock Set-Alm4dSharedWorkRepositoryGitAuthentication { }
                Mock Invoke-Alm4dProcess {
                    param($FilePath, $Arguments)
                    $null = $FilePath
                    $items = @($Arguments)
                    $succeeded = { param([string]$standardOutput) [pscustomobject]@{ ExitCode = 0; StdOut = $standardOutput; StdErr = '' } }
                    if ($items -contains 'init') { return (& $succeeded '') }
                    if ($items -contains 'remote' -and $items -contains 'add') { return (& $succeeded '') }
                    if ($items -contains 'fetch') {
                        if ($items -contains 'origin') { return (& $succeeded '') }
                        if ($items[-1] -eq $script:fallbackRef) {
                            return [pscustomobject]@{ ExitCode = 1; StdOut = ''; StdErr = "fatal: couldn't find remote ref $($script:fallbackRef)" }
                        }
                        return (& $succeeded '')
                    }
                    if ($items -contains 'rev-parse') {
                        $candidate = [string]$items[-1]
                        if ($candidate -eq 'refs/remotes/origin/main^{commit}') { return (& $succeeded 'current-sha') }
                        if ($candidate -eq $script:fallbackResolvedCandidate) { return (& $succeeded 'target-sha') }
                        return [pscustomobject]@{ ExitCode = 1; StdOut = ''; StdErr = '' }
                    }
                    if ($items -contains 'merge-base' -and $items[-1] -eq 'target-sha') { return (& $succeeded '') }
                    return (& $succeeded '')
                }

                $request = @{
                    sharedProvider     = 'GitHub'
                    sharedRepository   = 'acme/shared'
                    branch             = 'main'
                    organization       = ''
                    project            = ''
                    upstreamRepository = 'contoso/upstream'
                    upstreamRef        = $script:fallbackRef
                }
                $state = Get-Alm4dSharedUpdateRemoteState -Request $request -WorkRoot $script:fallbackWorkRoot

                $state.CurrentCommit | Should -Be 'current-sha'
                $state.TargetCommit | Should -Be 'target-sha'
                $state.Relationship | Should -Be 'fast-forward'
            }
            finally {
                Remove-Item -LiteralPath $script:fallbackWorkRoot -Recurse -Force -ErrorAction SilentlyContinue
            }
        }
    }
}

Describe 'alm4d Azure DevOps shared repository URLs' {
    It 'encodes the project name and keeps an Azure Repos repository .git suffix' {
        InModuleScope $script:moduleName {
            $script:recordedGitCalls = [System.Collections.Generic.List[string]]::new()
            Mock Set-Alm4dSharedWorkRepositoryGitAuthentication { }
            Mock Invoke-Alm4dProcess {
                param($FilePath, $Arguments)
                $null = $FilePath
                $script:recordedGitCalls.Add((@($Arguments) -join ' '))
                if (@($Arguments) -contains 'init' -or @($Arguments) -contains 'remote') {
                    return [pscustomobject]@{ ExitCode = 0; StdOut = ''; StdErr = '' }
                }
                return [pscustomobject]@{ ExitCode = 1; StdOut = ''; StdErr = 'stop' }
            }

            $null = Get-Alm4dSharedRepositoryTrackingMetadata `
                -SharedProvider 'azDO' `
                -SharedRepository 'shared.git' `
                -Branch main `
                -Organization 'acme' `
                -Project 'ALM Project'

            ($script:recordedGitCalls -join "`n") |
                Should -Match ([regex]::Escape('remote add origin https://dev.azure.com/acme/ALM%20Project/_git/shared.git'))
        }
    }

    It 'encodes the project name in the shared update origin URL' {
        InModuleScope $script:moduleName {
            $script:recordedGitCalls = [System.Collections.Generic.List[string]]::new()
            $script:workRoot = Join-Path ([System.IO.Path]::GetTempPath()) ("alm4d-azdo-url-" + [guid]::NewGuid().ToString('n'))
            $null = New-Item -ItemType Directory -Path $script:workRoot -Force
            try {
                Mock Set-Alm4dSharedWorkRepositoryGitAuthentication { }
                Mock Invoke-Alm4dProcess {
                    param($FilePath, $Arguments)
                    $null = $FilePath
                    $script:recordedGitCalls.Add((@($Arguments) -join ' '))
                    $succeeded = { param([string]$standardOutput) [pscustomobject]@{ ExitCode = 0; StdOut = $standardOutput; StdErr = '' } }
                    if (@($Arguments) -contains 'fetch') { return (& $succeeded '') }
                    if (@($Arguments) -contains 'rev-parse') { return (& $succeeded 'commit-one') }
                    return (& $succeeded '')
                }

                $request = @{
                    sharedProvider     = 'azDO'
                    sharedRepository   = 'shared.git'
                    branch             = 'main'
                    organization       = 'acme'
                    project            = 'ALM Project'
                    upstreamRepository = 'contoso/upstream'
                    upstreamRef        = 'main'
                }
                $state = Get-Alm4dSharedUpdateRemoteState -Request $request -WorkRoot $script:workRoot

                $state.Relationship | Should -Be 'up-to-date'
                ($script:recordedGitCalls -join "`n") |
                    Should -Match ([regex]::Escape('remote add origin https://dev.azure.com/acme/ALM%20Project/_git/shared.git'))
            }
            finally {
                Remove-Item -LiteralPath $script:workRoot -Recurse -Force -ErrorAction SilentlyContinue
            }
        }
    }

    It 'normalizes a GitHub shared repository name but not an Azure DevOps name' {
        InModuleScope $script:moduleName {
            $azdo = Get-Alm4dSharedUpdateRequestFromPayload -Payload @{
                sharedProvider     = 'azDO'
                sharedRepository   = 'shared.git'
                branch             = 'main'
                organization       = 'acme'
                project            = 'ALM Project'
                upstreamRepository = 'contoso/upstream.git'
                upstreamRef        = 'main'
            }
            $azdo.sharedRepository | Should -Be 'shared.git'
            $azdo.upstreamRepository | Should -Be 'contoso/upstream'

            $github = Get-Alm4dSharedUpdateRequestFromPayload -Payload @{
                sharedProvider     = 'GitHub'
                sharedRepository   = 'acme/shared.git'
                branch             = 'main'
                organization       = ''
                project            = ''
                upstreamRepository = 'contoso/upstream.git'
                upstreamRef        = 'main'
            }
            $github.sharedRepository | Should -Be 'acme/shared'
            $github.upstreamRepository | Should -Be 'contoso/upstream'
        }
    }
}
