#Requires -Version 7.2

<#
.SYNOPSIS
    Runs repository PowerShell syntax, analyzer, test and command-coverage gates.
.PARAMETER BaseRef
    Git comparison base. Without HeadRef, defaults to HEAD against the working tree.
.PARAMETER HeadRef
    Optional committed head. An omitted base uses its first parent; a zero base
    checks all source files in that commit.
.PARAMETER AllFilesCoverage
    Instruments every executable source file and writes the diagnostic
    TestResults/coverage-all-files.json. Without it only the changed files the
    coverage gate enforces are instrumented, which keeps local runs fast. CI passes
    it on coverage-enforcing runs so the published all-file report stays complete.
.PARAMETER SkipCoverage
    Skips command-coverage instrumentation, reports and the 65% threshold. Syntax,
    analyzer and Pester checks still run. CI uses it for pushes, tags, manual runs
    and upstream release tracking pull requests.
.PARAMETER ShardCount
    Runs the test files in this many child processes and merges their coverage and results.
    0 uses one shard per available processor. The default 1 runs Pester in this process.
    Sharding isolates the process-wide environment and $HOME changes the suites make, and it
    is faster on machines with more than one core.
.DESCRIPTION
    Imports pinned tools and checks tracked and non-ignored untracked PowerShell.
    Analyzer failures stop before Pester. Test and per-file coverage reports are
    saved under TestResults before test/coverage failures are reported.
#>
[CmdletBinding()]
param(
    [string]$BaseRef = '',
    [string]$HeadRef = '',
    [switch]$AllFilesCoverage,
    [switch]$SkipCoverage,
    [ValidateRange(0, 64)][int]$ShardCount = 1
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$repoRoot = Split-Path $PSScriptRoot -Parent
. (Join-Path $PSScriptRoot 'coverage.ps1')
. (Join-Path $PSScriptRoot 'analyzer.ps1')
. (Join-Path $PSScriptRoot 'sharding.ps1')
$policy = Import-PowerShellDataFile (Join-Path $PSScriptRoot 'powershell-validation.psd1')
if ($SkipCoverage) {
    # Remove reports before any analyzer or test failure can leave stale coverage in
    # TestResults for the workflow's always-run artifact upload.
    foreach ($staleReport in @(Get-StalePowerShellCoverageReportPath -RepositoryRoot $repoRoot)) {
        Remove-Item -LiteralPath $staleReport -Force
    }
}

function Format-PesterFailureSummary {
    param(
        [Parameter(Mandatory)]
        $Result
    )

    $failedBlocksCount = if ($null -ne $Result.PSObject.Properties['FailedBlocksCount']) {
        [int]$Result.FailedBlocksCount
    }
    else {
        0
    }
    if ($Result.FailedCount -eq 0 -and $Result.FailedContainersCount -eq 0 -and $failedBlocksCount -eq 0) {
        return $null
    }

    $lines = [System.Collections.Generic.List[string]]::new()
    $lines.Add('# Failed PowerShell tests')
    $lines.Add('')
    $lines.Add(('| Tests: {0} failed, {1} containers failed, {2} blocks failed' -f $Result.FailedCount, $Result.FailedContainersCount, $failedBlocksCount))
    $lines.Add('')
    $failedTests = @()
    if ($null -ne $Result.PSObject.Properties['Tests']) {
        $failedTests = @($Result.Tests | Where-Object Result -eq 'Failed')
    }
    $failedBlocks = @()
    if ($null -ne $Result.PSObject.Properties['FailedBlocks']) {
        $failedBlocks = @($Result.FailedBlocks | Where-Object Result -eq 'Failed')
    }
    if ($failedTests.Count -gt 0 -or $failedBlocks.Count -gt 0) {
        $lines.Add('| Test | Error |')
        $lines.Add('|---|---|')
        foreach ($test in @($failedTests) + @($failedBlocks)) {
            $name = ([string]$test.ExpandedName -replace '\|', '\|') -replace '[\r\n]+', ' '
            $errorRecords = @(
                if ($null -ne $test.PSObject.Properties['ErrorRecord']) {
                    @($test.ErrorRecord)
                }
            )
            $errorText = if ($errorRecords.Count -gt 0) {
                (@($errorRecords | ForEach-Object {
                    if ($null -ne $_.PSObject.Properties['Exception'] -and $null -ne $_.Exception) {
                        [string]$_.Exception.Message
                    }
                    else {
                        [string]$_
                    }
                }) -join '; ')
            }
            else {
                'See the detailed test result artifact.'
            }
            $errorText = ($errorText -replace '\|', '\|') -replace '[\r\n]+', ' '
            $lines.Add("| $name | $errorText |")
        }
    }
    else {
        $lines.Add('Individual failed tests were not reported; inspect the detailed test result artifact for container-level failures.')
    }
    $lines -join [Environment]::NewLine
}

foreach ($tool in $policy.Tools.GetEnumerator()) {
    Import-Module -Name $tool.Key -RequiredVersion $tool.Value -ErrorAction Stop
}

$trackedPaths = @(& git -C $repoRoot ls-files --cached --others --exclude-standard)
if ($LASTEXITCODE -ne 0) {
    throw 'Could not enumerate repository files.'
}
$sourcePaths = @($trackedPaths | Where-Object {
    $_ -match '\.(ps1|psm1|psd1|psrc|pssc|ps1xml|cdxml)$' -and
        (Test-Path -LiteralPath (Join-Path $repoRoot $_) -PathType Leaf)
} | Sort-Object -Unique)
# The shard runner is a child-process entry point: the parent's coverage cannot observe code
# that runs in the shard, so it is exercised by tests/Validation.Tests.ps1 instead.
$coverageExemptPaths = @('setup-azdo.ps1', 'setup-github.ps1', 'setup-gitlab.ps1', 'scripts/validation-shard.ps1')
$coveragePaths = @($sourcePaths | Where-Object {
    $_ -match '\.(ps1|psm1)$' -and
        $_ -notmatch '(^|/)tests/|\.Tests\.(ps1|psm1)$' -and
        $_ -notin $coverageExemptPaths
})
$exceptions = @{}
foreach ($exception in $policy.Exceptions) {
    if ([string]::IsNullOrWhiteSpace($exception.Reason)) {
        throw 'Every analyzer exception must have a justification.'
    }
    $key = '{0}|{1}|{2}|{3}' -f $exception.Path, $exception.Rule, $exception.Function, $exception.Source
    if ($exceptions.ContainsKey($key)) {
        throw "Duplicate analyzer exception: $key"
    }
    $exceptions[$key] = 0
}

$failures = [System.Collections.Generic.List[string]]::new()
foreach ($relativePath in $sourcePaths) {
    $fullPath = Join-Path $repoRoot $relativePath
    if ($relativePath -match '\.(ps1xml|cdxml)$') {
        try {
            $null = [xml](Get-Content -LiteralPath $fullPath -Raw)
        }
        catch {
            $failures.Add(('{0}: Invalid XML: {1}' -f $relativePath, $_.Exception.Message))
        }
        continue
    }
    $tokens = $null
    $parseErrors = $null
    $ast = [System.Management.Automation.Language.Parser]::ParseFile($fullPath, [ref]$tokens, [ref]$parseErrors)
    foreach ($parseError in $parseErrors) {
        $failures.Add(('{0}:{1}: {2}' -f $relativePath, $parseError.Extent.StartLineNumber, $parseError.Message))
    }
    if (@($parseErrors).Count -gt 0) {
        continue
    }
    if ($relativePath -match '\.(psrc|pssc)$') {
        continue
    }
    # Exceptions bind to source text and enclosing function, not shifting line numbers.
    foreach ($diagnostic in @(Invoke-EngineModuleScriptAnalyzer -Path $fullPath -Settings $policy.AnalyzerSettings)) {
        $node = $null
        $source = ''
        if ($null -ne $diagnostic.Extent) {
            $source = $diagnostic.Extent.Text
            $node = $ast.Find({
                param($candidate)
                $candidate.Extent.StartOffset -eq $diagnostic.Extent.StartOffset -and
                    $candidate.Extent.EndOffset -eq $diagnostic.Extent.EndOffset
            }, $true)
            if ($null -eq $node) {
                $node = $ast.FindAll({
                    param($candidate)
                    $candidate -is [System.Management.Automation.Language.FunctionDefinitionAst] -and
                        $candidate.Extent.StartOffset -le $diagnostic.Extent.StartOffset -and
                        $candidate.Extent.EndOffset -ge $diagnostic.Extent.EndOffset
                }, $true) | Sort-Object { $_.Extent.StartOffset } -Descending | Select-Object -First 1
            }
        }
        while ($null -ne $node -and $node -isnot [System.Management.Automation.Language.FunctionDefinitionAst]) {
            $node = $node.Parent
        }
        $functionName = if ($null -ne $node) { $node.Name } else { '<script>' }
        $key = '{0}|{1}|{2}|{3}' -f $relativePath.Replace('\', '/'), $diagnostic.RuleName, $functionName, $source
        if ($exceptions.ContainsKey($key)) {
            $exceptions[$key]++
        }
        else {
            $location = if ($null -ne $diagnostic.Line) { $diagnostic.Line } else { '<file>' }
            $failures.Add(('{0}:{1}: {2}: {3}' -f $relativePath, $location, $diagnostic.RuleName, $diagnostic.Message))
        }
    }
}
foreach ($key in $exceptions.Keys) {
    # Stale or ambiguous exceptions must fail rather than suppress future findings.
    if ($exceptions[$key] -ne 1) {
        $failures.Add("Analyzer exception must match exactly one finding; found $($exceptions[$key]): $key")
    }
}
if ($failures.Count -gt 0) {
    throw ($failures -join [Environment]::NewLine)
}
Write-Output "Parsed and analyzed $($sourcePaths.Count) PowerShell files; $($exceptions.Count) justified analyzer exceptions."

$modifiedFiles = @()
$coverageFiles = @()
if (-not $SkipCoverage) {
    $modifiedFiles = @(Get-ModifiedPowerShellFile -RepositoryRoot $repoRoot -BaseRef $BaseRef -HeadRef $HeadRef)
    $coverageFiles = @($modifiedFiles | Where-Object { $_ -notin $coverageExemptPaths })
}
# Pester pays a fixed cost for every file in CodeCoverage.Path, even when the file never
# executes, which is about a second per file here. Local runs therefore instrument only the
# files the gate enforces. -AllFilesCoverage adds every source file and the diagnostic
# all-file report, which CI publishes on coverage-enforcing runs.
$instrumentedPaths = @()
if (-not $SkipCoverage) {
    $instrumentedPaths = @(if ($AllFilesCoverage) { $coveragePaths } else { $coverageFiles })
}
$instrumentedFullPaths = @($instrumentedPaths | ForEach-Object { Join-Path $repoRoot $_ })
$configuration = New-PesterConfiguration
$configuration.Run.Path = Join-Path $repoRoot 'tests'
$configuration.Run.PassThru = $true
$configuration.Output.Verbosity = 'Normal'
$configuration.TestResult.Enabled = $true
$configuration.TestResult.OutputPath = Join-Path $repoRoot 'TestResults/powershell.xml'
$configuration.TestResult.OutputFormat = 'NUnitXml'
$configuration.CodeCoverage.Enabled = $instrumentedFullPaths.Count -gt 0
if ($instrumentedPaths.Count -gt 0) {
    $configuration.CodeCoverage.UseBreakpoints = $false
    $configuration.CodeCoverage.Path = $instrumentedFullPaths
    $configuration.CodeCoverage.OutputPath = Join-Path $repoRoot 'TestResults/coverage.xml'
    $configuration.CodeCoverage.OutputFormat = 'JaCoCo'
    $configuration.CodeCoverage.CoveragePercentTarget = 0
}
$shardCount = if ($ShardCount -gt 0) { $ShardCount } else { [Environment]::ProcessorCount }
if ($shardCount -gt 1) {
    $result = Invoke-ShardedPester -RepositoryRoot $repoRoot -ShardCount $shardCount -InstrumentedPath $instrumentedFullPaths
}
else {
    $result = Invoke-Pester -Configuration $configuration
}
$coverageReport = @()
if (-not $SkipCoverage) {
    # Coverage is disabled when nothing is instrumented, and Pester then reports no coverage data.
    # An empty result keeps the reports and the summary identical for an unchanged tree.
    $coverage = if ($null -ne $result.CodeCoverage) {
        $result.CodeCoverage
    }
    else {
        [pscustomobject]@{ CommandsExecuted = @(); CommandsMissed = @() }
    }
    $coverageReport = @(Get-PowerShellFileCoverage -RepositoryRoot $repoRoot -ModifiedFiles $coverageFiles -Coverage $coverage -MinimumPercent 65)
    $reportPath = Join-Path $repoRoot 'TestResults/coverage-files.json'
    ConvertTo-Json -InputObject $coverageReport -Depth 5 | Set-Content -LiteralPath $reportPath -Encoding utf8
    if ($AllFilesCoverage) {
        # Keep the diagnostic all-file report separate from the changed-file enforcement gate.
        $allFileCoverage = @(Get-PowerShellFileCoverage -RepositoryRoot $repoRoot -ModifiedFiles $coveragePaths -Coverage $coverage -MinimumPercent 65)
        ConvertTo-Json -InputObject $allFileCoverage -Depth 5 | Set-Content -LiteralPath (Join-Path $repoRoot 'TestResults/coverage-all-files.json') -Encoding utf8
    }
    $summary = [System.Collections.Generic.List[string]]::new()
    $summary.Add('# Changed PowerShell File Coverage')
    $summary.Add('')
    $summary.Add('Minimum command coverage: 65% per changed helper source file; entrypoint scripts are syntax- and integration-tested.')
    $summary.Add('')
    $summary.Add('| File | Executed / Total Commands | Coverage | Result |')
    $summary.Add('|---|---:|---:|---|')
    foreach ($entry in $coverageReport) {
        $summary.Add(('| {0} | {1} / {2} | {3:F2}% | {4} |' -f $entry.Path, $entry.ExecutedCommands, $entry.TotalCommands, $entry.Percent, $entry.Status))
    }
    if ($coverageReport.Count -eq 0) {
        $summary.Add('')
        $summary.Add('No executable PowerShell source files changed.')
    }
    $summaryText = $summary -join [Environment]::NewLine
    $summaryText | Set-Content -LiteralPath (Join-Path $repoRoot 'TestResults/coverage-summary.md') -Encoding utf8
    if (-not [string]::IsNullOrWhiteSpace($env:GITHUB_STEP_SUMMARY)) {
        $summaryText | Add-Content -LiteralPath $env:GITHUB_STEP_SUMMARY -Encoding utf8
    }
    Write-Output $summaryText
}
else {
    Write-Output 'Skipped PowerShell command coverage for this run.'
    if (-not [string]::IsNullOrWhiteSpace($env:GITHUB_STEP_SUMMARY)) {
        'PowerShell command coverage was skipped for this run.' | Add-Content -LiteralPath $env:GITHUB_STEP_SUMMARY -Encoding utf8
    }
}
$failureSummary = Format-PesterFailureSummary -Result $result
if (-not [string]::IsNullOrWhiteSpace($failureSummary)) {
    $failureSummary | Set-Content -LiteralPath (Join-Path $repoRoot 'TestResults/failed-tests-summary.md') -Encoding utf8
    if (-not [string]::IsNullOrWhiteSpace($env:GITHUB_STEP_SUMMARY)) {
        $failureSummary | Add-Content -LiteralPath $env:GITHUB_STEP_SUMMARY -Encoding utf8
    }
}
$failedBlocksCount = if ($null -ne $result.PSObject.Properties['FailedBlocksCount']) {
    [int]$result.FailedBlocksCount
}
else {
    0
}
if ($result.TotalCount -eq 0 -or $result.FailedCount -gt 0 -or $result.FailedContainersCount -gt 0 -or $failedBlocksCount -gt 0) {
    throw "Pester failed: $($result.FailedCount) tests, $($result.FailedContainersCount) containers, and $failedBlocksCount blocks failed."
}
Write-Output "Passed $($result.PassedCount) PowerShell tests."
if (-not $SkipCoverage) {
    $underCoveredFiles = @($coverageReport | Where-Object { -not $_.Passed })
    if ($underCoveredFiles.Count -gt 0) {
        throw "Changed PowerShell files below 65% command coverage: $($underCoveredFiles.Path -join ', ')."
    }
}