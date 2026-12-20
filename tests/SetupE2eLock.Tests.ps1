class SetupE2eLockFakeGitHubState {
    static [System.Collections.Generic.List[string]] $Calls = [System.Collections.Generic.List[string]]::new()
    static [hashtable] $TagMessages = @{}
    static [int] $TagCounter = 0
    static [object] $RefTagSha = $null
    static [object] $RefTagName = $null
    static [string] $RefObjectType = 'tag'
    static [bool] $DeleteFailure = $false
}
BeforeAll {
    $repositoryRoot = Split-Path $PSScriptRoot -Parent
    $script:e2eLockPath = Join-Path $repositoryRoot 'tools/SetupE2e/e2e-lock.ps1'
    . $script:e2eLockPath

    function gh {
        [CmdletBinding()]
        [OutputType([string])]
        param(
            [Parameter(ValueFromRemainingArguments)][string[]]$Arguments
        )

        [SetupE2eLockFakeGitHubState]::Calls.Add(($Arguments -join ' ')) | Out-Null
        $method = 'GET'
        $apiPath = ''
        $fields = @{}
        $index = 0
        while ($index -lt $Arguments.Count) {
            $argument = $Arguments[$index]
            if ($argument -eq 'api') {
                $index++
                continue
            }
            if ($argument -eq '--method') {
                $method = $Arguments[$index + 1]
                $index += 2
                continue
            }
            if ($argument -eq '-f') {
                $pair = $Arguments[$index + 1] -split '=', 2
                $fields[$pair[0]] = $pair[1]
                $index += 2
                continue
            }
            if ([string]::IsNullOrEmpty($apiPath)) {
                $apiPath = $argument
            }
            $index++
        }

        if ($apiPath -match '^repos/[^/]+/[^/]+/git/ref/tags/(?<tag>.+)$') {
            if ($null -eq [SetupE2eLockFakeGitHubState]::RefTagSha -or ([SetupE2eLockFakeGitHubState]::RefTagName -and [SetupE2eLockFakeGitHubState]::RefTagName -ne $Matches.tag)) {
                Write-Error 'gh: Not Found (HTTP 404)'
                $global:LASTEXITCODE = 1
                return
            }
            $global:LASTEXITCODE = 0
            return ([ordered]@{ ref = "refs/tags/$($Matches.tag)"; object = [ordered]@{ sha = [SetupE2eLockFakeGitHubState]::RefTagSha; type = [SetupE2eLockFakeGitHubState]::RefObjectType } } | ConvertTo-Json -Compress)
        }
        if ($method -eq 'GET' -and $apiPath -match '^repos/[^/]+/[^/]+/git/tags/(?<sha>[0-9a-f]+)$') {
            if (-not [SetupE2eLockFakeGitHubState]::TagMessages.ContainsKey($Matches.sha)) {
                Write-Error 'gh: Not Found (HTTP 404)'
                $global:LASTEXITCODE = 1
                return
            }
            $global:LASTEXITCODE = 0
            return ([ordered]@{ sha = $Matches.sha; message = [SetupE2eLockFakeGitHubState]::TagMessages[$Matches.sha] } | ConvertTo-Json -Compress)
        }
        if ($method -eq 'POST' -and $apiPath -match '^repos/[^/]+/[^/]+/git/tags$') {
            [SetupE2eLockFakeGitHubState]::TagCounter = [SetupE2eLockFakeGitHubState]::TagCounter + 1
            $tagSha = '{0:D40}' -f [SetupE2eLockFakeGitHubState]::TagCounter
            [SetupE2eLockFakeGitHubState]::TagMessages[$tagSha] = [string]$fields['message']
            $global:LASTEXITCODE = 0
            return ([ordered]@{ sha = $tagSha } | ConvertTo-Json -Compress)
        }
        if ($method -eq 'POST' -and $apiPath -match '^repos/[^/]+/[^/]+/git/refs$') {
            if ($null -ne [SetupE2eLockFakeGitHubState]::RefTagSha) {
                Write-Error 'gh: Reference already exists (HTTP 422)'
                $global:LASTEXITCODE = 1
                return
            }
            [SetupE2eLockFakeGitHubState]::RefTagName = ([string]$fields['ref'] -replace '^refs/tags/', '')
            [SetupE2eLockFakeGitHubState]::RefTagSha = [string]$fields['sha']
            [SetupE2eLockFakeGitHubState]::RefObjectType = 'tag'
            $global:LASTEXITCODE = 0
            return '{}'
        }
        if ($method -eq 'DELETE' -and $apiPath -match '^repos/[^/]+/[^/]+/git/refs/tags/(?<tag>.+)$') {
            if ($null -eq [SetupE2eLockFakeGitHubState]::RefTagSha) {
                Write-Error 'gh: Not Found (HTTP 404)'
                $global:LASTEXITCODE = 1
                return
            }
            if ([SetupE2eLockFakeGitHubState]::DeleteFailure) {
                Write-Error 'gh: Internal Server Error (HTTP 500)'
                $global:LASTEXITCODE = 1
                return
            }
            [SetupE2eLockFakeGitHubState]::RefTagSha = $null
            [SetupE2eLockFakeGitHubState]::RefTagName = $null
            $global:LASTEXITCODE = 0
            return ''
        }
        if ($method -eq 'GET' -and $apiPath -match '^repos/[^/]+/[^/]+$') {
            $global:LASTEXITCODE = 0
            return '{"default_branch":"main"}'
        }
        if ($method -eq 'GET' -and $apiPath -match '^repos/[^/]+/[^/]+/commits/main$') {
            $global:LASTEXITCODE = 0
            return '{"sha":"1111111111111111111111111111111111111111"}'
        }
        throw "Unexpected gh invocation: $($Arguments -join ' ')"
    }
}

Describe 'Setup E2E resource lock' {
    BeforeEach {
        [SetupE2eLockFakeGitHubState]::Calls.Clear()
        [SetupE2eLockFakeGitHubState]::TagMessages.Clear()
        [SetupE2eLockFakeGitHubState]::TagCounter = 0
        [SetupE2eLockFakeGitHubState]::RefTagSha = $null
        [SetupE2eLockFakeGitHubState]::RefTagName = $null
        [SetupE2eLockFakeGitHubState]::RefObjectType = 'tag'
        [SetupE2eLockFakeGitHubState]::DeleteFailure = $false
        $global:LASTEXITCODE = 0
    }
    It 'extracts GitHub repository names from HTTPS and SSH remotes' {
        Get-SetupE2eLockRepositoryFromRemoteUrl -RemoteUrl 'https://github.com/example-owner/example-repo.git' | Should -Be 'example-owner/example-repo'
        Get-SetupE2eLockRepositoryFromRemoteUrl -RemoteUrl 'https://github.com/example-owner/example-repo/' | Should -Be 'example-owner/example-repo'
        Get-SetupE2eLockRepositoryFromRemoteUrl -RemoteUrl 'git@github.com:example-owner/example-repo.git' | Should -Be 'example-owner/example-repo'
        { Get-SetupE2eLockRepositoryFromRemoteUrl -RemoteUrl 'https://dev.azure.com/example/project/_git/repo' } |
            Should -Throw '*Set lock.repository*'
    }

    It 'uses the remote origin and defaults when the configuration has no lock section' {
        $tempRepository = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path $tempRepository -Force | Out-Null
        & git -C $tempRepository init --quiet
        & git -C $tempRepository remote add origin 'https://github.com/example-owner/example-repo.git'

        $options = Get-SetupE2eLockOption -Config @{} -RepositoryRoot $tempRepository

        $options.Repository | Should -Be 'example-owner/example-repo'
        $options.Name | Should -Be 'shared'
        $options.LeaseMinutes | Should -Be 120
        $options.WaitSeconds | Should -Be 0
        $options.PollSeconds | Should -Be 10
    }

    It 'validates configured lock values' {
        $tempRepository = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path $tempRepository -Force | Out-Null
        & git -C $tempRepository init --quiet

        $options = Get-SetupE2eLockOption -Config @{
            lock = @{ repository = 'owner/repo'; name = 'github-e2e'; leaseMinutes = 30; waitSeconds = 15; pollSeconds = 3 }
        } -RepositoryRoot $tempRepository
        $options.Repository | Should -Be 'owner/repo'
        $options.Name | Should -Be 'github-e2e'
        $options.LeaseMinutes | Should -Be 30
        $options.WaitSeconds | Should -Be 15
        $options.PollSeconds | Should -Be 3

        { Get-SetupE2eLockOption -Config @{ lock = 'bad' } -RepositoryRoot $tempRepository } | Should -Throw '*must be a hashtable*'
        { Get-SetupE2eLockOption -Config @{ lock = @{ repository = 'invalid' } } -RepositoryRoot $tempRepository } | Should -Throw '*owner/repository format*'
        { Get-SetupE2eLockOption -Config @{ lock = @{ repository = 'owner/repo'; name = 'bad/name' } } -RepositoryRoot $tempRepository } | Should -Throw '*Invalid setup E2E lock name*'
        { Get-SetupE2eLockOption -Config @{ lock = @{ repository = 'owner/repo'; leaseMinutes = 0 } } -RepositoryRoot $tempRepository } | Should -Throw '*leaseMinutes*'
        { Get-SetupE2eLockOption -Config @{ lock = @{ repository = 'owner/repo'; waitSeconds = -1 } } -RepositoryRoot $tempRepository } | Should -Throw '*waitSeconds*'
        { Get-SetupE2eLockOption -Config @{ lock = @{ repository = 'owner/repo'; pollSeconds = 0 } } -RepositoryRoot $tempRepository } | Should -Throw '*pollSeconds*'
        { Get-SetupE2eLockOption -Config @{} -RepositoryRoot (Join-Path $TestDrive 'missing-repository') } | Should -Throw '*Cannot determine the GitHub origin repository*'
    }

    It 'collects branch, commit, pull request and owner metadata from the checkout' {
        $tempRepository = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path $tempRepository -Force | Out-Null
        & git -C $tempRepository init --quiet
        & git -C $tempRepository config user.name 'Example Tester'
        & git -C $tempRepository config user.email 'tester@example.invalid'
        Set-Content -LiteralPath (Join-Path $tempRepository 'file.txt') -Value 'fixture'
        & git -C $tempRepository add 'file.txt'
        & git -C $tempRepository commit --quiet -m 'fixture'
        $expectedCommit = (& git -C $tempRepository rev-parse HEAD).Trim()
        $expectedBranch = (& git -C $tempRepository rev-parse --abbrev-ref HEAD).Trim()

        $metadata = Get-SetupE2eLockRunInfo -RepositoryRoot $tempRepository -PullRequestNumber 42 -Owner 'agent@host'
        $metadata.Owner | Should -Be 'agent@host'
        $metadata.Branch | Should -Be $expectedBranch
        $metadata.Commit | Should -Be $expectedCommit
        $metadata.PullRequestNumber | Should -Be 42

        $savedPr = $env:GITHUB_PR_NUMBER
        try {
            $env:GITHUB_PR_NUMBER = '77'
            $metadata = Get-SetupE2eLockRunInfo -RepositoryRoot $tempRepository
            $metadata.PullRequestNumber | Should -Be 77
            $metadata.Owner | Should -Match '@'
        }
        finally {
            $env:GITHUB_PR_NUMBER = $savedPr
        }
        { Get-SetupE2eLockRunInfo -RepositoryRoot (Join-Path $TestDrive 'missing-repository') } | Should -Throw '*requires a Git checkout*'
    }

    It 'acquires, reads and releases one lease with full holder metadata' {
        $lock = Invoke-SetupE2eLock -Repository 'example-owner/examples' -Name 'shared' -Owner 'agent@host' -Branch 'feat/e2e' -Commit 'abcdef' -Scenario 'azdo-smoke' -PullRequestNumber 42 -LeaseMinutes 30 -WaitSeconds 0 -PollSeconds 1

        $lock.Repository | Should -Be 'example-owner/examples'
        $lock.Name | Should -Be 'shared'
        $lock.TagName | Should -Be 'e2e-lock-shared'
        $lock.Lease.leaseId | Should -Match '^[0-9a-f]{32}$'
        $lock.Lease.owner | Should -Be 'agent@host'
        $lock.Lease.pullRequest | Should -Be 42
        $lock.Lease.branch | Should -Be 'feat/e2e'
        $lock.Lease.commit | Should -Be 'abcdef'
        $lock.Lease.scenario | Should -Be 'azdo-smoke'
        $lock.Lease.state | Should -Be 'active'
        [SetupE2eLockFakeGitHubState]::RefTagSha | Should -Not -BeNullOrEmpty
        @([SetupE2eLockFakeGitHubState]::Calls | Where-Object { $_ -like 'api --method POST repos/example-owner/examples/git/tags -f tag=e2e-lock-shared -f message=*' }).Count |
            Should -BeGreaterThan 0

        $current = Get-SetupE2eLock -Repository 'example-owner/examples' -Name 'shared'
        $current.Lease.leaseId | Should -Be $lock.Lease.leaseId
        $message = Format-SetupE2eLockHolder -Lock $current
        $message | Should -Match 'PR #42'
        $message | Should -Match 'agent@host'
        $message | Should -Match 'azdo-smoke'
        $message | Should -Match 'ForceRelease'

        Invoke-SetupE2eLockRelease -Lease $lock
        [SetupE2eLockFakeGitHubState]::RefTagSha | Should -BeNullOrEmpty
        Get-SetupE2eLock -Repository 'example-owner/examples' -Name 'shared' | Should -BeNullOrEmpty
    }

    It 'rejects a second contender with the active holder details' {
        $first = Invoke-SetupE2eLock -Repository 'example-owner/examples' -Name 'shared' -Owner 'first@host' -Branch 'feat/first' -Commit '111' -Scenario 'github-smoke' -PullRequestNumber 41

        { Invoke-SetupE2eLock -Repository 'example-owner/examples' -Name 'shared' -Owner 'second@host' -Branch 'feat/second' -Commit '222' -Scenario 'azdo-smoke' -PullRequestNumber 42 } |
            Should -Throw '*PR #41*first@host*github-smoke*ForceRelease*'

        $current = Get-SetupE2eLock -Repository 'example-owner/examples' -Name 'shared'
        $current.Lease.leaseId | Should -Be $first.Lease.leaseId
        $current.Lease.owner | Should -Be 'first@host'
    }

    It 'waits for the holder to release when a wait time is configured' {
        $first = Invoke-SetupE2eLock -Repository 'example-owner/examples' -Name 'shared' -Owner 'first@host' -Branch 'feat/first' -Commit '111' -PullRequestNumber 41
        Mock Start-Sleep {
            [SetupE2eLockFakeGitHubState]::RefTagSha = $null
            [SetupE2eLockFakeGitHubState]::RefTagName = $null
        }

        $second = Invoke-SetupE2eLock -Repository 'example-owner/examples' -Name 'shared' -Owner 'second@host' -Branch 'feat/second' -Commit '222' -PullRequestNumber 42 -WaitSeconds 5 -PollSeconds 1

        $second.Lease.leaseId | Should -Not -Be $first.Lease.leaseId
        $second.Lease.owner | Should -Be 'second@host'
        Should -Invoke Start-Sleep -Times 1 -Exactly
    }

    It 'refuses to release a lease owned by another run and supports force release' {
        $first = Invoke-SetupE2eLock -Repository 'example-owner/examples' -Name 'shared' -Owner 'first@host' -Branch 'feat/first' -Commit '111' -PullRequestNumber 41
        $other = [pscustomobject]@{
            Repository = 'example-owner/examples'
            Name       = 'shared'
            TagName    = 'e2e-lock-shared'
            Lease      = [pscustomobject]@{ leaseId = 'other-lease-id' }
        }

        { Invoke-SetupE2eLockRelease -Lease $other } | Should -Throw '*Refusing to release*lease other-lease-id*'
        [SetupE2eLockFakeGitHubState]::RefTagSha | Should -Not -BeNullOrEmpty

        Invoke-SetupE2eLockRelease -Lease $other -Force
        [SetupE2eLockFakeGitHubState]::RefTagSha | Should -BeNullOrEmpty
        $first.Lease.leaseId | Should -Not -BeNullOrEmpty
    }

    It 'warns when releasing an absent lock and reports deletion errors' {
        $missing = [pscustomobject]@{
            Repository = 'example-owner/examples'
            Name       = 'shared'
            Lease      = [pscustomobject]@{ leaseId = 'missing' }
        }
        Invoke-SetupE2eLockRelease -Lease $missing -WarningVariable warnings -WarningAction SilentlyContinue
        $warnings | Should -Not -BeNullOrEmpty

        $lock = Invoke-SetupE2eLock -Repository 'example-owner/examples' -Name 'shared' -Owner 'first@host' -Branch 'main' -Commit '111'
        [SetupE2eLockFakeGitHubState]::DeleteFailure = $true
        { Invoke-SetupE2eLockRelease -Lease $lock } | Should -Throw '*Could not release setup E2E lock*HTTP 500*'
    }

    It 'throws rather than treating malformed or incompatible lock metadata as available' {
        [SetupE2eLockFakeGitHubState]::RefTagSha = 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa'
        [SetupE2eLockFakeGitHubState]::RefTagName = 'e2e-lock-shared'
        [SetupE2eLockFakeGitHubState]::TagMessages[[SetupE2eLockFakeGitHubState]::RefTagSha] = 'not json'
        { Get-SetupE2eLock -Repository 'example-owner/examples' -Name 'shared' } | Should -Throw '*unreadable lease metadata*'

        [SetupE2eLockFakeGitHubState]::TagMessages[[SetupE2eLockFakeGitHubState]::RefTagSha] = '{"leaseId":"abc"}'
        { Get-SetupE2eLock -Repository 'example-owner/examples' -Name 'shared' } | Should -Throw "*missing 'owner' metadata*"

        [SetupE2eLockFakeGitHubState]::TagMessages[[SetupE2eLockFakeGitHubState]::RefTagSha] = '{"owner":"x","branch":"b","commit":"c","scenario":"s","acquiredAt":"a","expiresAt":"e","state":"active"}'
        { Get-SetupE2eLock -Repository 'example-owner/examples' -Name 'shared' } | Should -Throw '*missing leaseId*'

        [SetupE2eLockFakeGitHubState]::RefObjectType = 'commit'
        { Get-SetupE2eLock -Repository 'example-owner/examples' -Name 'shared' } | Should -Throw '*not an annotated tag lease*'
    }

    It 'reports status and force-releases through the command line interface' {
        $statusOutput = & $script:e2eLockPath -Repository 'example-owner/examples' -Name 'shared' -Status
        ($statusOutput -join "`n") | Should -Match "No setup E2E lock 'shared' is held"

        $lock = Invoke-SetupE2eLock -Repository 'example-owner/examples' -Name 'shared' -Owner 'agent@host' -Branch 'feat/e2e' -Commit 'abcdef' -Scenario 'azdo-smoke' -PullRequestNumber 42
        $statusOutput = & $script:e2eLockPath -Repository 'example-owner/examples' -Name 'shared' -Status
        ($statusOutput -join "`n") | Should -Match 'PR #42'
        ($statusOutput -join "`n") | Should -Match "Lease ID: $($lock.Lease.leaseId)"

        { & $script:e2eLockPath -Repository 'example-owner/examples' -Name 'shared' -Release -LeaseId 'wrong' } | Should -Throw '*Refusing to release*'
        $releaseOutput = & $script:e2eLockPath -Repository 'example-owner/examples' -Name 'shared' -Release -LeaseId $lock.Lease.leaseId
        ($releaseOutput -join "`n") | Should -Match 'Released setup E2E lock'
        [SetupE2eLockFakeGitHubState]::RefTagSha | Should -BeNullOrEmpty

        { & $script:e2eLockPath -Repository 'example-owner/examples' -Name 'shared' } | Should -Throw '*exactly one of -Status, -Release or -ForceRelease*'
        { & $script:e2eLockPath -Repository 'invalid' -Name 'shared' -Status } | Should -Throw '*owner/repository format*'
        { & $script:e2eLockPath -Name 'shared' -Status } | Should -Throw '*Specify -Repository*'
        { & $script:e2eLockPath -Repository 'example-owner/examples' -Name 'shared' -Release } | Should -Throw '*Specify -LeaseId*'

        $lock = Invoke-SetupE2eLock -Repository 'example-owner/examples' -Name 'shared' -Owner 'agent@host' -Branch 'feat/e2e' -Commit 'abcdef'
        $forceOutput = & $script:e2eLockPath -Repository 'example-owner/examples' -Name 'shared' -ForceRelease
        ($forceOutput -join "`n") | Should -Match 'Force-released setup E2E lock'
        [SetupE2eLockFakeGitHubState]::RefTagSha | Should -BeNullOrEmpty

        $emptyForceOutput = & $script:e2eLockPath -Repository 'example-owner/examples' -Name 'shared' -ForceRelease
        ($emptyForceOutput -join "`n") | Should -Match 'nothing to force-release'
    }

    It 'force-releases a corrupt lock through the command line interface' {
        [SetupE2eLockFakeGitHubState]::RefTagSha = 'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb'
        [SetupE2eLockFakeGitHubState]::RefTagName = 'e2e-lock-shared'
        [SetupE2eLockFakeGitHubState]::TagMessages[[SetupE2eLockFakeGitHubState]::RefTagSha] = 'corrupt'
        $output = & $script:e2eLockPath -Repository 'example-owner/examples' -Name 'shared' -ForceRelease
        ($output -join "`n") | Should -Match 'Force-releasing unreadable or incompatible'
        [SetupE2eLockFakeGitHubState]::RefTagSha | Should -BeNullOrEmpty
    }
}

Describe 'Setup E2E lock configuration example' {
    It 'documents the exclusive shared-resource lock settings' {
        $example = Import-PowerShellDataFile -LiteralPath (Join-Path $repositoryRoot 'tools/SetupE2e/config.example.psd1')
        $example.lock.name | Should -Be 'shared'
        $example.lock.ContainsKey('repository') | Should -BeTrue
        $example.lock.waitSeconds | Should -Be 0
    }

    It 'keeps the shared skill copies identical and the custom agent discoverable' {
        $githubSkillPath = Join-Path $repositoryRoot '.github/skills/e2e-testing/SKILL.md'
        $agentsSkillPath = Join-Path $repositoryRoot '.agents/skills/e2e-testing/SKILL.md'
        $githubSkill = Get-Content -LiteralPath $githubSkillPath -Raw
        $agentsSkill = Get-Content -LiteralPath $agentsSkillPath -Raw
        $githubSkill | Should -Be $agentsSkill
        $githubSkill | Should -Match '(?m)^name: e2e-testing$'
        $githubSkill | Should -Match 'shared-resource lock'
        $githubSkill | Should -Match 'PR verification loop'

        $agent = Get-Content -LiteralPath (Join-Path $repositoryRoot '.github/agents/e2e-tester.agent.md') -Raw
        $agent | Should -Match '(?m)^name: e2e-tester$'
        $agent | Should -Match '(?m)^\s*-\s+e2e-testing\s*$'
    }
}

Describe 'Setup E2E lock completion' {
    BeforeAll {
        . (Join-Path $repositoryRoot 'tools/SetupE2e/Invoke-SetupE2e.ps1')
    }

    It 'keeps the lock held by default and prints cleanup/release instructions' {
        $lease = [pscustomobject]@{ Lease = [pscustomobject]@{ leaseId = 'lease-abc' } }
        $options = [pscustomobject]@{ Repository = 'example-owner/examples'; Name = 'shared' }

        $output = @(Complete-SetupE2eLockRun -LockLease $lease -Options $options -ExitCode 0)

        ($output -join "`n") | Should -Match "Setup E2E lock 'shared' in 'example-owner/examples' remains held \(lease lease-abc\)"
        ($output -join "`n") | Should -Match '-Release -LeaseId lease-abc'
        ($output -join "`n") | Should -Match '-Status'
    }

    It 'releases on successful exit when ReleaseLockOnSuccess is set' {
        $lease = [pscustomobject]@{ Lease = [pscustomobject]@{ leaseId = 'lease-abc' } }
        $options = [pscustomobject]@{ Repository = 'example-owner/examples'; Name = 'shared' }
        Mock Invoke-SetupE2eLockRelease {}

        $output = @(Complete-SetupE2eLockRun -LockLease $lease -Options $options -ExitCode 0 -ReleaseLockOnSuccess)
        ($output -join "`n") | Should -Match "Released setup E2E lock 'shared' in 'example-owner/examples' \(lease lease-abc\)"
        Should -Invoke Invoke-SetupE2eLockRelease -Times 1 -Exactly
    }

    It 'does not release a failed run even when ReleaseLockOnSuccess is set' {
        $lease = [pscustomobject]@{ Lease = [pscustomobject]@{ leaseId = 'lease-abc' } }
        $options = [pscustomobject]@{ Repository = 'example-owner/examples'; Name = 'shared' }
        Mock Invoke-SetupE2eLockRelease {}

        $failedOutput = @(Complete-SetupE2eLockRun -LockLease $lease -Options $options -ExitCode 2 -ReleaseLockOnSuccess)
        ($failedOutput -join "`n") | Should -Match 'remains held'
        Should -Invoke Invoke-SetupE2eLockRelease -Times 0 -Exactly

        $unknownOutput = @(Complete-SetupE2eLockRun -LockLease $lease -Options $options -ExitCode $null -ReleaseLockOnSuccess)
        ($unknownOutput -join "`n") | Should -Match 'remains held'
        Should -Invoke Invoke-SetupE2eLockRelease -Times 0 -Exactly
    }

    It 'warns and leaves the lock held when release fails' {
        $lease = [pscustomobject]@{ Lease = [pscustomobject]@{ leaseId = 'lease-abc' } }
        $options = [pscustomobject]@{ Repository = 'example-owner/examples'; Name = 'shared' }
        Mock Invoke-SetupE2eLockRelease { throw 'API unavailable' }

        $output = @(Complete-SetupE2eLockRun -LockLease $lease -Options $options -ExitCode 0 -ReleaseLockOnSuccess -WarningVariable warnings -WarningAction SilentlyContinue)

        ($warnings -join "`n") | Should -Match 'lock could not be released: API unavailable'
        ($output -join "`n") | Should -Match 'remains held'
    }
}
