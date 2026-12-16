BeforeAll {
    $repoRoot = Split-Path $PSScriptRoot -Parent
    . (Join-Path $repoRoot 'scripts/coverage.ps1')
}

Describe 'Per-file coverage threshold' {
    It 'passes exactly 65 percent and fails a separate module below the threshold' {
        $coveredPath = Join-Path $TestDrive 'covered.ps1'
        $uncoveredPath = Join-Path $TestDrive 'uncovered.psm1'
        $coverage = @{
            CommandsExecuted = @(
                1..65 | ForEach-Object { @{ File = $coveredPath } }
                1..64 | ForEach-Object { @{ File = $uncoveredPath } }
            )
            CommandsMissed = @(
                1..35 | ForEach-Object { @{ File = $coveredPath } }
                1..36 | ForEach-Object { @{ File = $uncoveredPath } }
            )
        }
        $report = @(Get-PowerShellFileCoverage -RepositoryRoot $TestDrive -ModifiedFiles covered.ps1,uncovered.psm1 -Coverage $coverage)
        $report[0].Percent | Should -Be 65
        $report[0].Passed | Should -BeTrue
        $report[1].Percent | Should -Be 64
        $report[1].Passed | Should -BeFalse
    }

    It 'fails a completely unexecuted file' {
        $coverage = @{ CommandsExecuted = @(); CommandsMissed = @(@{ File = (Join-Path $TestDrive 'uncovered.psm1') }) }
        $report = Get-PowerShellFileCoverage -RepositoryRoot $TestDrive -ModifiedFiles uncovered.psm1 -Coverage $coverage
        $report.Percent | Should -Be 0
        $report.Passed | Should -BeFalse
    }

    It 'marks files with no executable commands as not applicable' {
        $coverage = @{ CommandsExecuted = @(); CommandsMissed = @() }
        $report = Get-PowerShellFileCoverage -RepositoryRoot $TestDrive -ModifiedFiles empty.ps1 -Coverage $coverage
        $report.Status | Should -Be 'No executable commands'
        $report.Passed | Should -BeTrue
    }

    It 'returns no results when no source files changed' {
        $coverage = @{ CommandsExecuted = @(); CommandsMissed = @() }
        @(Get-PowerShellFileCoverage -RepositoryRoot $TestDrive -ModifiedFiles @() -Coverage $coverage).Count | Should -Be 0
    }
}

Describe 'Validation coverage routing' {
    It 'requires coverage for ordinary pull requests' {
        $eventPath = Join-Path $TestDrive 'ordinary-pr.json'
        Set-Content -LiteralPath $eventPath -Value (@{ pull_request = @{ labels = @(@{ name = 'dependencies' }) } } | ConvertTo-Json -Depth 5)

        Test-CoverageEnforcementRequired -EventName 'pull_request' -EventPath $eventPath | Should -BeTrue
    }

    It 'skips coverage for upstream-release labeled pull requests' {
        $eventPath = Join-Path $TestDrive 'upstream-pr.json'
        Set-Content -LiteralPath $eventPath -Value (@{ pull_request = @{ labels = @(@{ name = 'upstream-release' }) } } | ConvertTo-Json -Depth 5)

        Test-CoverageEnforcementRequired -EventName 'pull_request' -EventPath $eventPath | Should -BeFalse
    }

    It 'skips coverage for same-repository automated update branches before labels appear' {
        $eventPath = Join-Path $TestDrive 'upstream-branch-pr.json'
        Set-Content -LiteralPath $eventPath -Value (@{
                repository   = @{ full_name = 'acme/shared' }
                pull_request = @{ labels = @(); head = @{ ref = 'update/upstream-release/v1.2.3'; repo = @{ full_name = 'acme/shared' } } }
            } | ConvertTo-Json -Depth 5)

        Test-CoverageEnforcementRequired -EventName 'pull_request' -EventPath $eventPath | Should -BeFalse
    }

    It 'keeps coverage enforced for fork pull requests using an upstream release branch name' {
        $eventPath = Join-Path $TestDrive 'fork-branch-pr.json'
        Set-Content -LiteralPath $eventPath -Value (@{
                repository   = @{ full_name = 'acme/shared' }
                pull_request = @{ labels = @(); head = @{ ref = 'update/upstream-release/v1.2.3'; repo = @{ full_name = 'contributor/shared' } } }
            } | ConvertTo-Json -Depth 5)

        Test-CoverageEnforcementRequired -EventName 'pull_request' -EventPath $eventPath | Should -BeTrue
    }

    It 'skips coverage for non-pull-request events without reading a payload' -ForEach @(
        @{ EventName = 'push' }
        @{ EventName = 'workflow_dispatch' }
    ) {
        Test-CoverageEnforcementRequired -EventName $EventName -EventPath (Join-Path $TestDrive 'missing.json') | Should -BeFalse
    }

    It 'fails when a pull request event payload is missing' {
        { Test-CoverageEnforcementRequired -EventName 'pull_request' -EventPath (Join-Path $TestDrive 'missing.json') } |
            Should -Throw '*event payload is missing*'
    }
}

Describe 'Stale coverage report cleanup' {
    It 'lists merged and sharded reports while preserving unrelated test results' {
        $root = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        $results = Join-Path $root 'TestResults'
        New-Item -ItemType Directory -Path $results -Force | Out-Null
        foreach ($name in 'coverage.xml', 'coverage-files.json', 'coverage-all-files.json', 'coverage-summary.md', 'shard-instrumented.txt', 'shard-1-coverage.json', 'shard-2-coverage.xml', 'keep.txt', 'shard-1-summary.json') {
            Set-Content -LiteralPath (Join-Path $results $name) -Value 'stale'
        }

        @(Get-StalePowerShellCoverageReportPath -RepositoryRoot $root | ForEach-Object { Split-Path $_ -Leaf } | Sort-Object) |
            Should -Be @('coverage-all-files.json', 'coverage-files.json', 'coverage-summary.md', 'coverage.xml', 'shard-1-coverage.json', 'shard-2-coverage.xml', 'shard-instrumented.txt')
    }

    It 'lists only sharded reports when shard-only cleanup is requested' {
        $root = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        $results = Join-Path $root 'TestResults'
        New-Item -ItemType Directory -Path $results -Force | Out-Null
        foreach ($name in 'coverage.xml', 'coverage-files.json', 'shard-instrumented.txt', 'shard-1-coverage.json', 'shard-2-coverage.xml', 'keep.txt') {
            Set-Content -LiteralPath (Join-Path $results $name) -Value 'stale'
        }

        @(Get-StalePowerShellCoverageReportPath -RepositoryRoot $root -ShardOnly | ForEach-Object { Split-Path $_ -Leaf } | Sort-Object) |
            Should -Be @('shard-1-coverage.json', 'shard-2-coverage.xml', 'shard-instrumented.txt')
        @(Get-StalePowerShellCoverageReportPath -RepositoryRoot (Join-Path $root 'missing')).Count | Should -Be 0
    }
}

Describe 'Pester module coverage integration' {
    It 'records execution of an imported module' {
        $fixtureRoot = Join-Path $TestDrive 'module-coverage'
        New-Item -ItemType Directory -Path $fixtureRoot -Force | Out-Null
        # Run nested Pester in a child process so its coverage instrumentation cannot affect this run.
        # The embedded Get-FixtureValue is deliberately executable module code, not a Pester mock.
        Set-Content -LiteralPath (Join-Path $fixtureRoot 'Fixture.psm1') -Value @'
function Get-FixtureValue {
    return 42
}
'@
        Set-Content -LiteralPath (Join-Path $fixtureRoot 'Fixture.Tests.ps1') -Value @'
BeforeAll {
    Import-Module (Join-Path $PSScriptRoot 'Fixture.psm1') -Force
}
Describe 'Module fixture' {
    It 'returns its value' { Get-FixtureValue | Should -Be 42 }
}
'@
        # The nested run must use the pinned Pester, so read the version from the policy
        # instead of repeating it in the generated fixture.
        Set-Content -LiteralPath (Join-Path $fixtureRoot 'Run-Fixture.ps1') -Value (@'
$ErrorActionPreference = 'Stop'
Import-Module Pester -RequiredVersion __PESTER_VERSION__
$configuration = New-PesterConfiguration
$configuration.Run.Path = Join-Path $PSScriptRoot 'Fixture.Tests.ps1'
$configuration.Run.PassThru = $true
$configuration.Output.Verbosity = 'None'
$configuration.CodeCoverage.Enabled = $true
$configuration.CodeCoverage.Path = Join-Path $PSScriptRoot 'Fixture.psm1'
$configuration.CodeCoverage.OutputPath = Join-Path $PSScriptRoot 'coverage.xml'
$result = Invoke-Pester -Configuration $configuration
if ($result.FailedCount -gt 0) { throw 'Module fixture failed.' }
$result.CodeCoverage | ConvertTo-Json -Depth 8 | Set-Content (Join-Path $PSScriptRoot 'coverage.json')
'@.Replace('__PESTER_VERSION__', (Import-PowerShellDataFile (Join-Path $repoRoot 'scripts/powershell-validation.psd1')).Tools.Pester))
        & pwsh -NoProfile -File (Join-Path $fixtureRoot 'Run-Fixture.ps1') | Out-Null
        $LASTEXITCODE | Should -Be 0
        $coverage = Get-Content -LiteralPath (Join-Path $fixtureRoot 'coverage.json') -Raw | ConvertFrom-Json
        $report = Get-PowerShellFileCoverage -RepositoryRoot $fixtureRoot -ModifiedFiles Fixture.psm1 -Coverage $coverage
        $report.TotalCommands | Should -BeGreaterThan 0
        $report.Percent | Should -Be 100
        $report.Passed | Should -BeTrue
    }
}

Describe 'Modified PowerShell file selection' {
    BeforeEach {
        # Use real Git state in a disposable repository; never stage or rename this checkout's files.
        $repositoryRoot = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path $repositoryRoot -Force | Out-Null
        & git -C $repositoryRoot init --quiet
        & git -C $repositoryRoot config user.email test@example.com
        & git -C $repositoryRoot config user.name 'Coverage Tests'
        Set-Content -LiteralPath (Join-Path $repositoryRoot 'existing.ps1') -Value "Write-Output 'original'"
        Set-Content -LiteralPath (Join-Path $repositoryRoot 'removed.ps1') -Value "Write-Output 'original'"
        & git -C $repositoryRoot add .
        & git -C $repositoryRoot commit --quiet -m initial
        $script:baseCommit = & git -C $repositoryRoot rev-parse HEAD
    }

    It 'includes changed scripts and modules but excludes tests and data/XML files' {
        Add-Content -LiteralPath (Join-Path $repositoryRoot 'existing.ps1') -Value "Write-Output 'modified'"
        Set-Content -LiteralPath (Join-Path $repositoryRoot 'added.psm1') -Value "Write-Output 'new'"
        & git -C $repositoryRoot add added.psm1
        Set-Content -LiteralPath (Join-Path $repositoryRoot 'untracked.ps1') -Value "Write-Output 'new'"
        Set-Content -LiteralPath (Join-Path $repositoryRoot 'Example.Tests.ps1') -Value ''
        Set-Content -LiteralPath (Join-Path $repositoryRoot 'config.psd1') -Value '@{}'
        Set-Content -LiteralPath (Join-Path $repositoryRoot 'format.ps1xml') -Value '<Configuration />'
        @(Get-ModifiedPowerShellFile -RepositoryRoot $repositoryRoot) | Should -Be @('added.psm1', 'existing.ps1', 'untracked.ps1')
    }

    It 'includes an untracked module when tracked files also changed' {
        # The untracked list is a separate git call; a path merged into the previous
        # output would silently escape the coverage gate.
        Add-Content -LiteralPath (Join-Path $repositoryRoot 'existing.ps1') -Value "Write-Output 'modified'"
        Set-Content -LiteralPath (Join-Path $repositoryRoot 'only-untracked.psm1') -Value "Write-Output 'new'"
        @(Get-ModifiedPowerShellFile -RepositoryRoot $repositoryRoot) | Should -Be @('existing.ps1', 'only-untracked.psm1')
    }

    It 'compares committed changes and includes rename targets rather than deleted files' {
        & git -C $repositoryRoot mv existing.ps1 renamed.psm1
        & git -C $repositoryRoot rm --quiet removed.ps1
        & git -C $repositoryRoot commit --quiet -m rename
        @(Get-ModifiedPowerShellFile -RepositoryRoot $repositoryRoot -BaseRef $script:baseCommit -HeadRef HEAD) | Should -Be @('renamed.psm1')
    }

    It 'checks all sources for the first commit of a new branch' {
        @(Get-ModifiedPowerShellFile -RepositoryRoot $repositoryRoot -BaseRef ('0' * 40) -HeadRef HEAD) | Should -Be @('existing.ps1', 'removed.ps1')
    }

    It 'handles module filenames containing spaces' {
        Set-Content -LiteralPath (Join-Path $repositoryRoot 'module with spaces.psm1') -Value "Write-Output 'new'"
        @(Get-ModifiedPowerShellFile -RepositoryRoot $repositoryRoot) | Should -Be @('module with spaces.psm1')
    }

    It 'uses the previous commit for manual and tag CI runs' {
        Add-Content -LiteralPath (Join-Path $repositoryRoot 'existing.ps1') -Value "Write-Output 'modified'"
        & git -C $repositoryRoot add existing.ps1
        & git -C $repositoryRoot commit --quiet -m update
        @(Get-ModifiedPowerShellFile -RepositoryRoot $repositoryRoot -HeadRef HEAD) | Should -Be @('existing.ps1')
    }
}
Describe 'Shard coverage merge' {
    It 'unions executed commands and keeps a command missed only when every shard missed it' {
        $file = Join-Path $TestDrive 'source.ps1'
        $first = [pscustomobject]@{ File = $file; StartLine = 1; StartColumn = 1; Command = 'Get-First' }
        $second = [pscustomobject]@{ File = $file; StartLine = 2; StartColumn = 1; Command = 'Get-Second' }
        $missedEverywhere = [pscustomobject]@{ File = $file; StartLine = 3; StartColumn = 1; Command = 'Get-Missed' }

        $merged = Merge-PowerShellCoverage -Coverage @(
            [pscustomobject]@{ CommandsExecuted = @($first); CommandsMissed = @($second, $missedEverywhere) }
            [pscustomobject]@{ CommandsExecuted = @($first, $second); CommandsMissed = @($missedEverywhere) }
        )

        @($merged.CommandsExecuted).Count | Should -Be 2
        @($merged.CommandsMissed).Count | Should -Be 1
        @($merged.CommandsMissed)[0].Command | Should -Be 'Get-Missed'
    }

    It 'accepts coverage projected through JSON like the shard reports' {
        $file = Join-Path $TestDrive 'source.ps1'
        $command = [pscustomobject]@{ File = $file; StartLine = 4; StartColumn = 1; Command = 'Get-Demo' }
        $projected = [pscustomobject]@{ CommandsExecuted = @(); CommandsMissed = @($command) } |
            ConvertTo-Json -Depth 4 | ConvertFrom-Json

        $merged = Merge-PowerShellCoverage -Coverage @($projected)
        $report = @(Get-PowerShellFileCoverage -RepositoryRoot $TestDrive -ModifiedFiles @('source.ps1') -Coverage $merged)

        $report[0].Percent | Should -Be 0
        $report[0].Status | Should -Be 'Failed'
    }
}
