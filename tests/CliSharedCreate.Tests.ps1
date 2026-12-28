[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Test fixtures create isolated temporary repositories under the test drive.')]
param()

$script:repoRoot = Split-Path $PSScriptRoot -Parent
$env:ALM4D_CLI_TESTING = '1'
Import-Module (Join-Path $script:repoRoot 'cli/Alm4Dataverse.Cli.psd1') -Force
$script:moduleName = 'Alm4Dataverse.Cli'

    function global:Add-SharedCreateGitConfig {
        param([string]$Path, [string]$ActualUrl, [string]$InsteadOf)
        Add-Content -LiteralPath $Path -Value @"
[url "$ActualUrl"]
    insteadOf = $InsteadOf
"@
    }

    function global:New-SharedCreateFixture {
        param(
            [Parameter(Mandatory)][string]$RootPath,
            [string]$Provider = 'GitHub',
            [string]$UpstreamRepository = 'acme/upstream',
            [string]$TargetRepository = 'acme/new-shared',
            [string]$Branch = 'main',
            [switch]$PopulateTargetBranch,
            [switch]$TargetBranchAhead
        )
        $root = Join-Path $RootPath ("shared-create-" + [guid]::NewGuid().ToString('n'))
        $null = New-Item -ItemType Directory -Path $root -Force
        $upstreamBare = Join-Path $root 'upstream.git'
        $targetBare = Join-Path $root 'target.git'
        $upstreamWork = Join-Path $root 'upstream-work'
        $gitConfig = Join-Path $root 'gitconfig'
        Set-Content -LiteralPath $gitConfig -Value "[credential]`n    helper = `n" -NoNewline
        $env:GIT_CONFIG_GLOBAL = $gitConfig

        & git init --bare --quiet $upstreamBare | Out-Null
        & git init --bare --quiet $targetBare | Out-Null
        & git init --quiet --initial-branch=$Branch $upstreamWork | Out-Null
        & git -C $upstreamWork config user.name 'Fixture'
        & git -C $upstreamWork config user.email 'fixture@example.invalid'
        & git -C $upstreamWork config commit.gpgsign false
        Set-Content -LiteralPath (Join-Path $upstreamWork 'shared.txt') -Value 'base' -NoNewline
        & git -C $upstreamWork add shared.txt | Out-Null
        & git -C $upstreamWork commit --quiet -m 'Base' | Out-Null
        & git -C $upstreamWork remote add origin $upstreamBare | Out-Null
        & git -C $upstreamWork push --quiet -u origin $Branch | Out-Null
        $baseCommit = (& git -C $upstreamWork rev-parse HEAD).Trim()
        if ($PopulateTargetBranch) {
            & git -C $upstreamWork push --quiet $targetBare $Branch | Out-Null
        }
        if ($TargetBranchAhead) {
            Set-Content -LiteralPath (Join-Path $upstreamWork 'new.txt') -Value 'new' -NoNewline
            & git -C $upstreamWork add new.txt | Out-Null
            & git -C $upstreamWork commit --quiet -m 'Upstream update' | Out-Null
            & git -C $upstreamWork push --quiet origin $Branch | Out-Null
        }

        Add-SharedCreateGitConfig -Path $gitConfig -ActualUrl ([Uri]::new($upstreamBare).AbsoluteUri) -InsteadOf "https://github.com/$UpstreamRepository.git"
        $targetUrl = if ($Provider -eq 'GitHub') {
            "https://github.com/$TargetRepository.git"
        }
        else {
            'https://dev.azure.com/acme/MyProject/_git/new-shared'
        }
        Add-SharedCreateGitConfig -Path $gitConfig -ActualUrl ([Uri]::new($targetBare).AbsoluteUri) -InsteadOf $targetUrl

        return [pscustomobject]@{
            Root          = $root
            UpstreamBare  = $upstreamBare
            TargetBare    = $targetBare
            UpstreamWork  = $upstreamWork
            BaseCommit    = $baseCommit
            Branch        = $Branch
            Provider      = $Provider
            UpstreamRepo  = $UpstreamRepository
            TargetUrl     = $targetUrl
        }
    }

    function global:Invoke-SharedCreateCli {
        param(
            [string[]]$Arguments,
            [Parameter(Mandatory)][string]$StateDir,
            [switch]$Human
        )
        $cliArgs = @($Arguments)
        if (-not $Human) { $cliArgs += @('--output', 'json') }
        $result = Invoke-Alm4dCli -Arguments $cliArgs -StateDir $StateDir
        $envelope = $result.Envelope
        if ($envelope -is [hashtable]) { $envelope = [pscustomobject]$envelope }
        return [pscustomobject]@{ ExitCode = $result.ExitCode; Output = $result.Output; Envelope = $envelope; Data = $envelope.data }
    }

    function global:Get-SharedCreateGitHead {
        param([string]$BarePath, [string]$Branch)
        $output = @(& git --git-dir $BarePath rev-parse --verify "refs/heads/$Branch" 2>$null)
        if ($LASTEXITCODE -ne 0) { return '' }
        return ([string]$output[0]).Trim()
    }

AfterAll {
    Remove-Item Env:\ALM4D_CLI_TESTING -ErrorAction SilentlyContinue
}

Describe 'alm4d shared create' {
    InModuleScope 'Alm4Dataverse.Cli' {
        BeforeEach {
            $script:OriginalGitConfigGlobal = $env:GIT_CONFIG_GLOBAL
            $script:OriginalGhToken = $env:GH_TOKEN
            $script:OriginalAzDoToken = $env:AZURE_DEVOPS_EXT_PAT
            $script:OriginalGitTerminalPrompt = $env:GIT_TERMINAL_PROMPT
            $env:GH_TOKEN = 'fixture-github-token'
            $env:AZURE_DEVOPS_EXT_PAT = 'fixture-azdo-pat'
            $env:GIT_TERMINAL_PROMPT = '0'
            $script:State = Join-Path $TestDrive ("state-" + [guid]::NewGuid().ToString('n'))
            $script:githubApiCalls = [System.Collections.Generic.List[object]]::new()
            $script:azdoApiCalls = [System.Collections.Generic.List[object]]::new()
            $script:githubLogin = 'acme'
            $script:githubRepoExists = $false
            $script:azdoReposExist = @()

            Mock Invoke-Alm4dGitHubApi {
                param($Endpoint, $Method = 'GET', $Body, [switch]$Optional)
                $script:githubApiCalls.Add([pscustomobject]@{ Endpoint = $Endpoint; Method = $Method; Body = $Body; Optional = [bool]$Optional })
                if ($Endpoint -eq 'user') { return @{ login = $script:githubLogin } }
                if ($Endpoint -eq 'repos/acme/upstream/forks' -and $Method -eq 'POST') {
                    $script:githubRepoExists = $true
                    return @{ full_name = 'acme/new-shared' }
                }
                if ($Endpoint -match '^repos/[^/]+/[^/]+$' -and $Method -eq 'GET') {
                    if ($script:githubRepoExists) { return @{ full_name = $Endpoint.Substring(6) } }
                    return $null
                }
                if ($Method -eq 'POST') {
                    if ($Endpoint -match '/forks$') { $script:githubRepoExists = $true }
                    return @{ full_name = 'acme/new-shared'; html_url = 'https://github.com/acme/new-shared' }
                }
                return $null
            }
            Mock Invoke-Alm4dAzDoApi {
                param($Organization, $Project, $Path, $Method = 'GET', $Body, [switch]$Optional, [switch]$OrganizationLevel)
                $null = @($Optional, $OrganizationLevel)
                $script:azdoApiCalls.Add([pscustomobject]@{ Organization = $Organization; Project = $Project; Path = $Path; Method = $Method; Body = $Body })
                if ($Method -eq 'GET' -and $Path -like 'git/repositories?*') {
                    return @{ value = @($script:azdoReposExist | ForEach-Object { @{ name = $_ } }) }
                }
                if ($Method -eq 'POST' -and $Path -like 'git/repositories?*') {
                    return @{ id = 'repo-id'; name = [string]$Body.name; webUrl = 'https://dev.azure.com/acme/MyProject/_git/new-shared' }
                }
                return $null
            }
        }

        AfterEach {
            $env:GIT_CONFIG_GLOBAL = $script:OriginalGitConfigGlobal
            $env:GH_TOKEN = $script:OriginalGhToken
            $env:AZURE_DEVOPS_EXT_PAT = $script:OriginalAzDoToken
            $env:GIT_TERMINAL_PROMPT = $script:OriginalGitTerminalPrompt
        }

        It 'plans and applies private GitHub shared repository creation and seeding' {
            $fixture = New-SharedCreateFixture -RootPath $TestDrive -Provider 'GitHub'
            $result = Invoke-SharedCreateCli -StateDir $script:State -Arguments @('shared', 'create', '--github', 'acme/new-shared', '--upstream-github', 'acme/upstream', '--upstream-ref', 'main', '--visibility', 'private', '--yes')
            $result.ExitCode | Should -Be 0 -Because $(if ($result.Envelope.errors) { $result.Envelope.errors[0].message } else { 'no error' })
            $result.Data.status | Should -Be 'succeeded'
            $result.Data.actions.Count | Should -Be 2
            $result.Data.actions[0].type | Should -Be 'shared.repository.create'
            $result.Data.actions[1].type | Should -Be 'shared.repository.seed'
            $result.Data.actions[1].status | Should -Be 'applied'
            (Get-SharedCreateGitHead -BarePath $fixture.TargetBare -Branch 'main') | Should -Be (Get-SharedCreateGitHead -BarePath $fixture.UpstreamBare -Branch 'main')
            $postCall = @($script:githubApiCalls | Where-Object { $_.Method -eq 'POST' -and $_.Endpoint -eq 'user/repos' })
            $postCall.Count | Should -Be 1
            $postCall[0].Body.private | Should -BeTrue
            $postCall[0].Body.auto_init | Should -BeFalse
            $postCall[0].Body.name | Should -Be 'new-shared'
            @($script:githubApiCalls | Where-Object { $_.Endpoint -eq 'repos/acme/upstream/forks' }).Count | Should -Be 0
        }

        It 'creates a private repository in an organization endpoint when the owner differs from the signed-in user' {
            $null = New-SharedCreateFixture -RootPath $TestDrive -Provider 'GitHub'
            $script:githubLogin = 'octocat'
            $result = Invoke-SharedCreateCli -StateDir $script:State -Arguments @('shared', 'create', '--github', 'acme/new-shared', '--upstream-github', 'acme/upstream', '--upstream-ref', 'main', '--visibility', 'private', '--yes')
            $result.ExitCode | Should -Be 0 -Because $(if ($result.Envelope.errors) { $result.Envelope.errors[0].message } else { 'no error' })
            @($script:githubApiCalls | Where-Object { $_.Method -eq 'POST' -and $_.Endpoint -eq 'orgs/acme/repos' }).Count | Should -Be 1
        }

        It 'creates and aligns a public GitHub fork to the selected upstream ref' {
            $fixture = New-SharedCreateFixture -RootPath $TestDrive -Provider 'GitHub' -PopulateTargetBranch -TargetBranchAhead
            $result = Invoke-SharedCreateCli -StateDir $script:State -Arguments @('shared', 'create', '--github', 'acme/new-shared', '--upstream-github', 'acme/upstream', '--upstream-ref', 'main', '--visibility', 'public', '--yes')
            $result.ExitCode | Should -Be 0 -Because $(if ($result.Envelope.errors) { $result.Envelope.errors[0].message } else { 'no error' })
            $expected = (Get-SharedCreateGitHead -BarePath $fixture.UpstreamBare -Branch 'main')
            (Get-SharedCreateGitHead -BarePath $fixture.TargetBare -Branch 'main') | Should -Be $expected
            $forkCall = @($script:githubApiCalls | Where-Object { $_.Endpoint -eq 'repos/acme/upstream/forks' -and $_.Method -eq 'POST' })
            $forkCall.Count | Should -Be 1
            $forkCall[0].Body.name | Should -Be 'new-shared'
            $forkCall[0].Body.ContainsKey('organization') | Should -BeFalse
            $seedAction = @($result.Data.actions | Where-Object { $_.type -eq 'shared.repository.seed' })[0]
            $seedAction.details.Changed | Should -BeTrue
        }

        It 'forks into an organization when the signed-in user owns a different account' {
            $null = New-SharedCreateFixture -RootPath $TestDrive -Provider 'GitHub' -TargetRepository 'contoso/new-shared' -PopulateTargetBranch
            $script:githubLogin = 'octocat'
            $result = Invoke-SharedCreateCli -StateDir $script:State -Arguments @('shared', 'create', '--github', 'contoso/new-shared', '--upstream-github', 'acme/upstream', '--upstream-ref', 'main', '--visibility', 'public', '--yes')
            $result.ExitCode | Should -Be 0 -Because $(if ($result.Envelope.errors) { $result.Envelope.errors[0].message } else { 'no error' })
            $forkCall = @($script:githubApiCalls | Where-Object { $_.Endpoint -eq 'repos/acme/upstream/forks' -and $_.Method -eq 'POST' })
            $forkCall.Count | Should -Be 1
            $forkCall[0].Body.organization | Should -Be 'contoso'
        }

        It 'creates an Azure Repos repository and seeds it from upstream' {
            $fixture = New-SharedCreateFixture -RootPath $TestDrive -Provider 'azDO'
            $result = Invoke-SharedCreateCli -StateDir $script:State -Arguments @('shared', 'create', '--azdo', 'acme/MyProject/new-shared', '--upstream-github', 'acme/upstream', '--upstream-ref', 'main', '--yes')
            $result.ExitCode | Should -Be 0 -Because $(if ($result.Envelope.errors) { $result.Envelope.errors[0].message } else { 'no error' })
            $post = @($script:azdoApiCalls | Where-Object { $_.Method -eq 'POST' -and $_.Path -like 'git/repositories*' })
            $post.Count | Should -Be 1
            $post[0].Organization | Should -Be 'acme'
            $post[0].Project | Should -Be 'MyProject'
            $post[0].Body.name | Should -Be 'new-shared'
            (Get-SharedCreateGitHead -BarePath $fixture.TargetBare -Branch 'main') | Should -Be (Get-SharedCreateGitHead -BarePath $fixture.UpstreamBare -Branch 'main')
        }

        It 'blocks creation when the target GitHub repository already exists' {
            $null = New-SharedCreateFixture -RootPath $TestDrive -Provider 'GitHub'
            $script:githubRepoExists = $true
            $result = Invoke-SharedCreateCli -StateDir $script:State -Arguments @('shared', 'create', '--github', 'acme/new-shared', '--upstream-github', 'acme/upstream', '--upstream-ref', 'main', '--yes')
            $result.ExitCode | Should -Be 4
            $result.Data.status | Should -Be 'blocked'
            ($result.Data.blockers -join ' ') | Should -Match 'already exists'
            @($script:githubApiCalls | Where-Object { $_.Method -eq 'POST' }).Count | Should -Be 0
        }

        It 'blocks creation when the target Azure DevOps repository already exists' {
            $null = New-SharedCreateFixture -RootPath $TestDrive -Provider 'azDO'
            $script:azdoReposExist = @('new-shared')
            $result = Invoke-SharedCreateCli -StateDir $script:State -Arguments @('shared', 'create', '--azdo', 'acme/MyProject/new-shared', '--upstream-github', 'acme/upstream', '--upstream-ref', 'main', '--yes')
            $result.ExitCode | Should -Be 4
            $result.Data.status | Should -Be 'blocked'
            ($result.Data.blockers -join ' ') | Should -Match 'already exists'
            @($script:azdoApiCalls | Where-Object { $_.Method -eq 'POST' }).Count | Should -Be 0
        }

        It 'rejects invalid create options and local targets' {
            $fixture = New-SharedCreateFixture -RootPath $TestDrive -Provider 'GitHub'
            $visibility = Invoke-SharedCreateCli -StateDir $script:State -Arguments @('shared', 'create', '--github', 'acme/new-shared', '--visibility', 'internal')
            $visibility.ExitCode | Should -Be 2
            $visibility.Envelope.errors[0].code | Should -Be 'invalid_value'
            $azdoPublic = Invoke-SharedCreateCli -StateDir $script:State -Arguments @('shared', 'create', '--azdo', 'acme/MyProject/new-shared', '--visibility', 'public')
            $azdoPublic.ExitCode | Should -Be 2
            $branch = Invoke-SharedCreateCli -StateDir $script:State -Arguments @('shared', 'create', '--github', 'acme/new-shared', '--branch', 'bad branch')
            $branch.ExitCode | Should -Be 2
            $upstream = Invoke-SharedCreateCli -StateDir $script:State -Arguments @('shared', 'create', '--github', 'acme/new-shared', '--upstream-github', 'not-a-repo')
            $upstream.ExitCode | Should -Be 2
            $local = Invoke-SharedCreateCli -StateDir $script:State -Arguments @('shared', 'create', '--local', $fixture.Root)
            $local.ExitCode | Should -Be 4
            $local.Data.status | Should -Be 'blocked'
            ($local.Data.blockers -join ' ') | Should -Match 'requires a GitHub, Azure DevOps or GitLab target'
        }

        It 'fails clearly when the upstream ref cannot be resolved' {
            $null = New-SharedCreateFixture -RootPath $TestDrive -Provider 'GitHub'
            $result = Invoke-SharedCreateCli -StateDir $script:State -Arguments @('shared', 'create', '--github', 'acme/new-shared', '--upstream-github', 'acme/upstream', '--upstream-ref', 'missing-branch', '--yes')
            $result.ExitCode | Should -Be 4
            $result.Envelope.errors[0].code | Should -Be 'upstream_ref_not_found'
        }

        It 'rejects a stale plan when upstream moves before apply' {
            $fixture = New-SharedCreateFixture -RootPath $TestDrive -Provider 'GitHub'
            $stage = Invoke-SharedCreateCli -StateDir $script:State -Arguments @('shared', 'create', '--github', 'acme/new-shared', '--upstream-github', 'acme/upstream', '--upstream-ref', 'main', '--change-set', 'create-shared')
            $stage.ExitCode | Should -Be 0 -Because $(if ($stage.Envelope.errors) { $stage.Envelope.errors[0].message } else { 'no error' })
            $plan = Invoke-SharedCreateCli -StateDir $script:State -Arguments @('change-set', 'plan', 'create-shared')
            $plan.ExitCode | Should -Be 0 -Because $(if ($plan.Envelope.errors) { $plan.Envelope.errors[0].message } else { 'no error' })
            $plan.Data.status | Should -Be 'ready'
            Set-Content -LiteralPath (Join-Path $fixture.UpstreamWork 'later.txt') -Value 'later' -NoNewline
            & git -C $fixture.UpstreamWork add later.txt | Out-Null
            & git -C $fixture.UpstreamWork commit --quiet -m 'Later upstream change' | Out-Null
            & git -C $fixture.UpstreamWork push --quiet origin main | Out-Null
            $apply = Invoke-SharedCreateCli -StateDir $script:State -Arguments @('apply', $plan.Data.planId, '--yes')
            $apply.ExitCode | Should -Be 4
            $apply.Envelope.errors[0].code | Should -Be 'plan_stale'
            @($script:githubApiCalls | Where-Object { $_.Method -eq 'POST' }).Count | Should -Be 0
        }
    }
}
