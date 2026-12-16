#Requires -Version 7.2

<#
.SYNOPSIS
    Runs validation shards and merges their results.
.DESCRIPTION
    Dot-sourced by Test-PowerShell.ps1 after scripts/coverage.ps1, which supplies
    Merge-PowerShellCoverage. The orchestration runs in the validator process, while
    Pester and its coverage run in child processes, so this file is kept separate from
    the entry point and exercised in process by tests/Sharding.Tests.ps1.
#>

function ConvertTo-ShardFailureRecord {
    <#
    .SYNOPSIS
        Rebuilds a failed test or block record from a shard summary.
    .DESCRIPTION
        Format-PesterFailureSummary reads ErrorRecord entries, so the parent recreates a
        minimal record whose exception message is the text the shard captured.
    #>
    param(
        [Parameter(Mandatory)]$Failure
    )

    [pscustomobject]@{
        Result       = 'Failed'
        ExpandedName = [string]$Failure.Name
        ErrorRecord  = @([pscustomobject]@{ Exception = [pscustomobject]@{ Message = [string]$Failure.Message } })
    }
}

function Write-MergedTestResult {
    <#
    .SYNOPSIS
        Combines the shard NUnit documents into TestResults/powershell.xml.
    .DESCRIPTION
        Copies every test-suite element from the shard reports into one document and
        recomputes the root counters, so the published artifact keeps the same shape as
        an unsharded run.
    #>
    param(
        [Parameter(Mandatory)][AllowEmptyCollection()][object[]]$Documents,
        [Parameter(Mandatory)][string]$Path,
        [Parameter(Mandatory)][int]$Total,
        [Parameter(Mandatory)][int]$Failed
    )

    $merged = [System.Xml.XmlDocument]::new()
    $root = $merged.CreateElement('test-results')
    $merged.AppendChild($root) | Out-Null
    $root.SetAttribute('name', 'Pester')
    $root.SetAttribute('total', [string]$Total)
    $root.SetAttribute('errors', '0')
    $root.SetAttribute('failures', [string]$Failed)
    $root.SetAttribute('not-run', '0')
    $root.SetAttribute('inconclusive', '0')
    $root.SetAttribute('ignored', '0')
    $root.SetAttribute('skipped', '0')
    $root.SetAttribute('invalid', '0')
    $root.SetAttribute('date', (Get-Date -Format 'yyyy-MM-dd'))
    $root.SetAttribute('time', (Get-Date -Format 'HH:mm:ss'))
    foreach ($document in $Documents) {
        foreach ($node in @($document.DocumentElement.ChildNodes)) {
            if ($node.LocalName -eq 'test-suite') {
                $root.AppendChild($merged.ImportNode($node, $true)) | Out-Null
            }
        }
    }
    $merged.Save($Path)
}

function Invoke-ShardedPester {
    <#
    .SYNOPSIS
        Runs the test files in child processes and merges their results.
    .DESCRIPTION
        Each shard runs Pester in its own process, which isolates the process-wide
        environment variables and $HOME changes the suites make; Pester's own parallel
        mode uses runspaces in one process and would race. Shards are balanced with the
        previous run's per-container times when that report exists.
        Coverage is unioned per command, failed tests and blocks are gathered for the
        failure summary, and the NUnit reports are merged into one artifact. With no
        instrumented paths the shards write no coverage reports and CodeCoverage is empty.
    .PARAMETER RepositoryRoot
        Repository root containing tests/, scripts/ and TestResults/.
    .PARAMETER ShardCount
        Requested shards. Clamped to the number of test files.
    .PARAMETER InstrumentedPath
        Source files every shard instruments, so their coverage can be unioned.
    .OUTPUTS
        PSCustomObject with the counts, failures and merged coverage that the rest of
        the validator consumes.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$RepositoryRoot,
        [Parameter(Mandatory)][int]$ShardCount,
        [Parameter(Mandatory)][AllowEmptyCollection()][string[]]$InstrumentedPath
    )

    $testRoot = Join-Path $RepositoryRoot 'tests'
    $testFiles = @(Get-ChildItem -LiteralPath $testRoot -Filter '*.Tests.ps1' -Recurse -File |
            ForEach-Object FullName | Sort-Object)
    if ($testFiles.Count -eq 0) {
        throw "No PowerShell test files were found under $testRoot."
    }
    $shardCount = [Math]::Min($ShardCount, $testFiles.Count)
    $previousResult = Join-Path $RepositoryRoot 'TestResults/powershell.xml'
    $shards = @(Get-TestShardAssignment -TestPath $testFiles -ShardCount $shardCount -PreviousReportPath $previousResult)

    $runner = Join-Path $RepositoryRoot 'scripts/validation-shard.ps1'
    $executable = (Get-Process -Id $PID).Path
    if ([string]::IsNullOrWhiteSpace($executable)) {
        $executable = (Get-Command -Name 'pwsh' -CommandType Application | Select-Object -First 1).Source
    }
    New-Item -ItemType Directory -Path (Join-Path $RepositoryRoot 'TestResults') -Force | Out-Null
    $instrumentedListPath = Join-Path $RepositoryRoot 'TestResults/shard-instrumented.txt'
    if ($InstrumentedPath.Count -gt 0) {
        $InstrumentedPath | Set-Content -LiteralPath $instrumentedListPath -Encoding utf8
    }
    else {
        # Empty instrumentation may reuse a TestResults directory with earlier shard reports.
        foreach ($staleReport in @(Get-StalePowerShellCoverageReportPath -RepositoryRoot $RepositoryRoot -ShardOnly)) {
            Remove-Item -LiteralPath $staleReport -Force
        }
    }

    $runs = [System.Collections.Generic.List[object]]::new()
    foreach ($shard in $shards) {
        $listPath = Join-Path $RepositoryRoot "TestResults/shard-$($shard.Index)-files.txt"
        $shard.Files | Set-Content -LiteralPath $listPath -Encoding utf8
        $arguments = @(
            '-NoLogo'
            '-NoProfile'
            '-File'
            $runner
            '-RepositoryRoot'
            $RepositoryRoot
            '-TestListPath'
            $listPath
            '-TestResultPath'
            (Join-Path $RepositoryRoot "TestResults/shard-$($shard.Index).xml")
            '-CoveragePath'
            (Join-Path $RepositoryRoot "TestResults/shard-$($shard.Index)-coverage.json")
            '-SummaryPath'
            (Join-Path $RepositoryRoot "TestResults/shard-$($shard.Index)-summary.json")
        )
        if ($InstrumentedPath.Count -gt 0) {
            $arguments += @('-InstrumentedListPath', $instrumentedListPath)
        }
        $startInfo = [System.Diagnostics.ProcessStartInfo]::new()
        $startInfo.FileName = $executable
        foreach ($argument in $arguments) {
            $startInfo.ArgumentList.Add($argument)
        }
        $startInfo.WorkingDirectory = $RepositoryRoot
        $startInfo.UseShellExecute = $false
        $startInfo.RedirectStandardOutput = $true
        $startInfo.RedirectStandardError = $true
        $process = [System.Diagnostics.Process]::Start($startInfo)
        $runs.Add([pscustomobject]@{
                Shard   = $shard
                Process = $process
                Stdout  = $process.StandardOutput.ReadToEndAsync()
                Stderr  = $process.StandardError.ReadToEndAsync()
            })
    }

    foreach ($run in $runs) {
        $run.Process.WaitForExit()
        $logPath = Join-Path $RepositoryRoot "TestResults/shard-$($run.Shard.Index).log"
        $run.Stdout.GetAwaiter().GetResult() | Set-Content -LiteralPath $logPath -Encoding utf8
        $errorText = $run.Stderr.GetAwaiter().GetResult()
        if (-not [string]::IsNullOrWhiteSpace($errorText)) {
            $errorText | Add-Content -LiteralPath $logPath -Encoding utf8
        }
        if ($run.Process.ExitCode -ne 0) {
            throw "Validation shard $($run.Shard.Index) could not report results; see TestResults/shard-$($run.Shard.Index).log."
        }
    }

    $total = 0
    $passed = 0
    $failed = 0
    $containers = 0
    $blocks = 0
    $failedTests = [System.Collections.Generic.List[object]]::new()
    $failedBlocks = [System.Collections.Generic.List[object]]::new()
    $coverageShards = [System.Collections.Generic.List[object]]::new()
    $documents = [System.Collections.Generic.List[object]]::new()
    foreach ($run in $runs) {
        $summaryPath = Join-Path $RepositoryRoot "TestResults/shard-$($run.Shard.Index)-summary.json"
        if (-not (Test-Path -LiteralPath $summaryPath)) {
            throw "Validation shard $($run.Shard.Index) reported no results; see TestResults/shard-$($run.Shard.Index).log."
        }
        $summary = Get-Content -LiteralPath $summaryPath -Raw | ConvertFrom-Json
        $total += [int]$summary.TotalCount
        $passed += [int]$summary.PassedCount
        $failed += [int]$summary.FailedCount
        $containers += [int]$summary.FailedContainersCount
        $blocks += [int]$summary.FailedBlocksCount
        # An empty JSON array projects to $null, and @($null) still enumerates once.
        foreach ($failure in @($summary.Failed | Where-Object { $null -ne $_ })) {
            $failedTests.Add((ConvertTo-ShardFailureRecord -Failure $failure))
        }
        foreach ($failure in @($summary.FailedBlocks | Where-Object { $null -ne $_ })) {
            $failedBlocks.Add((ConvertTo-ShardFailureRecord -Failure $failure))
        }
        if ($InstrumentedPath.Count -gt 0) {
            $coverageShards.Add((Get-Content -LiteralPath (Join-Path $RepositoryRoot "TestResults/shard-$($run.Shard.Index)-coverage.json") -Raw | ConvertFrom-Json))
        }
        $documents.Add([xml](Get-Content -LiteralPath (Join-Path $RepositoryRoot "TestResults/shard-$($run.Shard.Index).xml") -Raw))
    }

    Write-MergedTestResult -Documents @($documents) -Path (Join-Path $RepositoryRoot 'TestResults/powershell.xml') -Total $total -Failed $failed

    # No instrumented paths means no shard wrote a coverage report; return the same empty
    # shape an unsharded run produces when coverage is disabled.
    $coverage = if ($coverageShards.Count -gt 0) {
        Merge-PowerShellCoverage -Coverage @($coverageShards)
    }
    else {
        [pscustomobject]@{ CommandsExecuted = @(); CommandsMissed = @() }
    }
    [pscustomobject]@{
        TotalCount            = $total
        PassedCount           = $passed
        FailedCount           = $failed
        FailedContainersCount = $containers
        FailedBlocksCount     = $blocks
        Tests                 = @($failedTests)
        FailedBlocks          = @($failedBlocks)
        CodeCoverage          = $coverage
    }
}

function Get-TestShardAssignment {
    <#
    .SYNOPSIS
        Splits test files across shards, balancing by the previous run's costs.
    .DESCRIPTION
        A container's time cannot be split, so the slowest container sets the floor for a
        sharded run. Files are therefore assigned heaviest-first to the shard with the
        least accumulated weight. Weights come from the container times in the previous
        NUnit report; without it every file weighs the same and the split is even.
    .PARAMETER TestPath
        Test file paths to distribute.
    .PARAMETER ShardCount
        Number of shards. Clamped to the file count by the caller.
    .PARAMETER PreviousReportPath
        NUnit report from an earlier run, used as the cost source when it exists.
    .OUTPUTS
        One object per shard with Index, Weight and the assigned Files.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string[]]$TestPath,
        [Parameter(Mandatory)][int]$ShardCount,
        [string]$PreviousReportPath = ''
    )

    $weights = @{}
    if (-not [string]::IsNullOrWhiteSpace($PreviousReportPath) -and (Test-Path -LiteralPath $PreviousReportPath)) {
        try {
            $previous = [xml](Get-Content -LiteralPath $PreviousReportPath -Raw)
            foreach ($suite in $previous.SelectNodes("//*[local-name()='test-suite']")) {
                # Pester writes container suites with the test file path as the name and the
                # elapsed seconds in time, so the next run can balance using real costs.
                $elapsed = [double]$suite.time
                if ($suite.name -and $suite.name -like '*.Tests.ps1' -and $elapsed -gt 0) {
                    $weights[$suite.name] = $elapsed
                }
            }
        }
        catch {
            $weights = @{}
        }
    }

    $shards = @(for ($index = 1; $index -le $ShardCount; $index++) {
            [pscustomobject]@{
                Index  = $index
                Weight = 0.0
                Files  = [System.Collections.Generic.List[string]]::new()
            }
        })
    $ordered = $TestPath | ForEach-Object {
        [pscustomobject]@{
            Path   = $_
            Weight = if ($weights.ContainsKey($_)) { $weights[$_] } else { 1.0 }
        }
    } | Sort-Object -Property Weight -Descending
    foreach ($file in $ordered) {
        $target = $shards | Sort-Object -Property Weight | Select-Object -First 1
        $target.Files.Add($file.Path)
        $target.Weight += $file.Weight
    }
    $shards
}
