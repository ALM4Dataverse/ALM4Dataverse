BeforeAll {
    $repoRoot = Split-Path $PSScriptRoot -Parent
    . (Join-Path $repoRoot 'scripts/coverage.ps1')
    . (Join-Path $repoRoot 'scripts/sharding.ps1')
}

Describe 'Shard assignment' {
    It 'assigns every file exactly once and balances unknown costs evenly' {
        $files = @('a.Tests.ps1', 'b.Tests.ps1', 'c.Tests.ps1', 'd.Tests.ps1')
        $shards = @(Get-TestShardAssignment -TestPath $files -ShardCount 2)

        @($shards).Count | Should -Be 2
        $assigned = @($shards | ForEach-Object { $_.Files } | Sort-Object)
        $assigned | Should -Be ($files | Sort-Object)
        $shards[0].Weight | Should -Be 2
        $shards[1].Weight | Should -Be 2
    }

    It 'keeps a heavy file alone on its shard and balances the rest' {
        $reportPath = Join-Path $TestDrive 'powershell.xml'
        Set-Content -LiteralPath $reportPath -Value @'
<?xml version="1.0" encoding="utf-8"?>
<test-results>
  <test-suite type="TestFixture" name="C:\repo\tests\slow.Tests.ps1" time="300" />
  <test-suite type="TestFixture" name="C:\repo\tests\a.Tests.ps1" time="100" />
  <test-suite type="TestFixture" name="C:\repo\tests\b.Tests.ps1" time="100" />
</test-results>
'@
        $files = @('C:\repo\tests\slow.Tests.ps1', 'C:\repo\tests\a.Tests.ps1', 'C:\repo\tests\b.Tests.ps1')
        $shards = @(Get-TestShardAssignment -TestPath $files -ShardCount 2 -PreviousReportPath $reportPath)

        @($shards[0].Files) | Should -Be @('C:\repo\tests\slow.Tests.ps1')
        $shards[0].Weight | Should -Be 300
        @($shards[1].Files | Sort-Object) | Should -Be @('C:\repo\tests\a.Tests.ps1', 'C:\repo\tests\b.Tests.ps1')
        $shards[1].Weight | Should -Be 200
    }

    It 'falls back to even weights when the previous report is unusable' {
        $reportPath = Join-Path $TestDrive 'broken.xml'
        Set-Content -LiteralPath $reportPath -Value '<not-xml'
        $files = @('x.Tests.ps1', 'y.Tests.ps1')

        $shards = @(Get-TestShardAssignment -TestPath $files -ShardCount 2 -PreviousReportPath $reportPath)

        $shards[0].Weight | Should -Be 1
        $shards[1].Weight | Should -Be 1
    }
}

Describe 'Sharded run' {
    BeforeAll {
        function Initialize-ShardFixture {
            <#
            .SYNOPSIS
                Builds a disposable repository the shard runner can execute.
            #>
            param(
                [Parameter(Mandatory)][string]$Root,
                [Parameter(Mandatory)][string]$PassingTest,
                [Parameter(Mandatory)][string]$SecondTest
            )

            New-Item -ItemType Directory -Path (Join-Path $Root 'tests'), (Join-Path $Root 'scripts'), (Join-Path $Root 'TestResults') -Force | Out-Null
            Set-Content -LiteralPath (Join-Path $Root 'tests/One.Tests.ps1') -Value $PassingTest
            Set-Content -LiteralPath (Join-Path $Root 'tests/Two.Tests.ps1') -Value $SecondTest
            # The runner reads the pinned tool versions, so supply the same Pester pin.
            $policy = Import-PowerShellDataFile (Join-Path $repoRoot 'scripts/powershell-validation.psd1')
            $policyText = "@{ Tools = @{ Pester = '" + $policy.Tools.Pester + "' } }"
            Set-Content -LiteralPath (Join-Path $Root 'scripts/powershell-validation.psd1') -Value $policyText
            Copy-Item -LiteralPath (Join-Path $repoRoot 'scripts/validation-shard.ps1') -Destination (Join-Path $Root 'scripts/validation-shard.ps1')
        }
    }

    It 'merges passing shards and records the combined report' {
        $root = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        Initialize-ShardFixture -Root $root -PassingTest @'
Describe 'one' { It 'passes' { 1 | Should -Be 1 } }
'@ -SecondTest @'
Describe 'two' { It 'also passes' { 2 | Should -Be 2 } }
'@
        foreach ($staleName in 'shard-1-coverage.json', 'shard-1-coverage.xml', 'shard-instrumented.txt', 'keep.txt') {
            Set-Content -LiteralPath (Join-Path $root "TestResults/$staleName") -Value 'stale'
        }

        $result = Invoke-ShardedPester -RepositoryRoot $root -ShardCount 2 -InstrumentedPath @()

        $result.TotalCount | Should -Be 2
        $result.PassedCount | Should -Be 2
        $result.FailedCount | Should -Be 0
        @($result.Tests).Count | Should -Be 0
        @($result.CodeCoverage.CommandsExecuted).Count | Should -Be 0
        @(Get-ChildItem -LiteralPath (Join-Path $root 'TestResults') -Filter 'shard-*-coverage.*').Count | Should -Be 0
        Test-Path -LiteralPath (Join-Path $root 'TestResults/shard-instrumented.txt') | Should -BeFalse
        Test-Path -LiteralPath (Join-Path $root 'TestResults/keep.txt') | Should -BeTrue
        $report = [xml](Get-Content -LiteralPath (Join-Path $root 'TestResults/powershell.xml') -Raw)
        $report.'test-results'.total | Should -Be '2'
        $report.'test-results'.failures | Should -Be '0'
    }

    It 'carries failure text from a shard into the merged summary' {
        $root = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        Initialize-ShardFixture -Root $root -PassingTest @'
Describe 'one' { It 'passes' { 1 | Should -Be 1 } }
'@ -SecondTest @'
Describe 'two' { It 'fails as designed' { 1 | Should -Be 2 } }
'@

        $result = Invoke-ShardedPester -RepositoryRoot $root -ShardCount 2 -InstrumentedPath @()

        $result.TotalCount | Should -Be 2
        $result.FailedCount | Should -Be 1
        @($result.Tests).Count | Should -Be 1
        $result.Tests[0].ExpandedName | Should -BeLike '*fails as designed*'
        $result.Tests[0].ErrorRecord[0].Exception.Message | Should -Not -BeNullOrEmpty
        $report = [xml](Get-Content -LiteralPath (Join-Path $root 'TestResults/powershell.xml') -Raw)
        $report.'test-results'.failures | Should -Be '1'
    }

    It 'writes each shard coverage report to a separate XML path' {
        $root = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        Initialize-ShardFixture -Root $root -PassingTest @'
Describe 'one' {
    It 'executes the instrumented source' {
        $result = & (Join-Path (Split-Path $PSScriptRoot -Parent) 'scripts/coverage-fixture.ps1')
        $result | Should -Be 'covered'
    }
}
'@ -SecondTest @'
Describe 'two' {
    It 'also executes the instrumented source' {
        $result = & (Join-Path (Split-Path $PSScriptRoot -Parent) 'scripts/coverage-fixture.ps1')
        $result | Should -Be 'covered'
    }
}
'@
        $sourcePath = Join-Path $root 'scripts/coverage-fixture.ps1'
        Set-Content -LiteralPath $sourcePath -Value "Write-Output 'covered'"

        $result = Invoke-ShardedPester -RepositoryRoot $root -ShardCount 2 -InstrumentedPath @($sourcePath)

        $result.PassedCount | Should -Be 2
        $coverageReports = @(Get-ChildItem -LiteralPath (Join-Path $root 'TestResults') -Filter 'shard-*-coverage.xml')
        $coverageReports.Count | Should -Be 2
        @($coverageReports.Name | Sort-Object -Unique).Count | Should -Be 2
        Test-Path -LiteralPath (Join-Path $root 'coverage.xml') | Should -BeFalse
    }
}
