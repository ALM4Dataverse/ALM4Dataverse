#Requires -Version 7.2

<#
.SYNOPSIS
    Runs one validation shard and records its results for the parent process.
.DESCRIPTION
    Invoked by Test-PowerShell.ps1 when -ShardCount is greater than 1. Each shard runs
    Pester over a subset of the test files in its own process, which isolates the
    process-wide environment variables and $HOME changes that the suites make. The
    parent then merges the coverage, test results and failure summaries.

    The shard writes up to three files:
    - TestResultPath: NUnit XML, merged by the parent into TestResults/powershell.xml.
    - CoveragePath: the Pester coverage object, including executed and missed commands,
      which the parent unions with the other shards. Written only when the shard
      instruments files. Pester's JaCoCo report is written beside it with an .xml
      extension so concurrent shards do not share the default path.
    - SummaryPath: counts and failed test names with their error text, which the parent
      turns into the failure summary and the exit decision.

    Test failures do not fail this script. It exits non-zero only when it cannot run
    the shard at all, so the parent can report a single merged result.
.PARAMETER RepositoryRoot
    Repository root. Used to read the pinned tool versions and to resolve paths.
.PARAMETER TestListPath
    File containing one absolute test file path per line.
.PARAMETER TestResultPath
    NUnit XML output path for this shard.
.PARAMETER CoveragePath
    JSON output path for this shard's coverage data. Written only when the shard
    instruments files; the Pester JaCoCo report uses the same path with an .xml
    extension.
.PARAMETER SummaryPath
    JSON output path for this shard's counts and failures.
.PARAMETER InstrumentedListPath
    File containing one absolute source path to instrument per line. Every shard
    receives the same list so the parent can union their coverage without knowing
    which shard executed which file. An empty list disables coverage and writes no
    coverage report.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$RepositoryRoot,
    [Parameter(Mandatory)][string]$TestListPath,
    [Parameter(Mandatory)][string]$TestResultPath,
    [Parameter(Mandatory)][string]$CoveragePath,
    [Parameter(Mandatory)][string]$SummaryPath,
    [string]$InstrumentedListPath = ''
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$policy = Import-PowerShellDataFile (Join-Path $RepositoryRoot 'scripts/powershell-validation.psd1')
foreach ($tool in $policy.Tools.GetEnumerator()) {
    Import-Module -Name $tool.Key -RequiredVersion $tool.Value -ErrorAction Stop
}

$testPath = @(Get-Content -LiteralPath $TestListPath | Where-Object { $_ })
$instrumentedPath = @()
if (-not [string]::IsNullOrWhiteSpace($InstrumentedListPath) -and (Test-Path -LiteralPath $InstrumentedListPath)) {
    $instrumentedPath = @(Get-Content -LiteralPath $InstrumentedListPath | Where-Object { $_ })
}

$configuration = New-PesterConfiguration
$configuration.Run.Path = $testPath
$configuration.Run.PassThru = $true
$configuration.Output.Verbosity = 'Normal'
$configuration.TestResult.Enabled = $true
$configuration.TestResult.OutputPath = $TestResultPath
$configuration.TestResult.OutputFormat = 'NUnitXml'
if ($instrumentedPath.Count -gt 0) {
    $configuration.CodeCoverage.Enabled = $true
    $configuration.CodeCoverage.UseBreakpoints = $false
    $configuration.CodeCoverage.Path = $instrumentedPath
    # Pester's default coverage.xml is shared by concurrent shard processes.
    $configuration.CodeCoverage.OutputPath = [System.IO.Path]::ChangeExtension($CoveragePath, '.xml')
    $configuration.CodeCoverage.OutputFormat = 'JaCoCo'
    $configuration.CodeCoverage.CoveragePercentTarget = 0
}

# Tests save and restore $global:LASTEXITCODE, which the unsharded validator leaves set by
# running git during analysis. A shard runs no native command first, so initialize it to the
# value PowerShell reports after a successful command. tests/Pester.BeforeContainer.ps1 does
# the same for stand-alone runs; this also covers a shard whose first container fails to load.
if (-not (Test-Path variable:global:LASTEXITCODE)) {
    $global:LASTEXITCODE = 0
}
$result = Invoke-Pester -Configuration $configuration

if ($instrumentedPath.Count -gt 0) {
    if ($null -ne $result.CodeCoverage) {
        $result.CodeCoverage | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath $CoveragePath -Encoding utf8
    }
    else {
        [pscustomobject]@{ CommandsExecuted = @(); CommandsMissed = @() } |
            ConvertTo-Json -Depth 6 | Set-Content -LiteralPath $CoveragePath -Encoding utf8
    }
}

function Get-FailureRecord {
    <#
    .SYNOPSIS
        Projects a failed test or block into the shape the parent merges.
    #>
    param(
        [Parameter(Mandatory)]$Item
    )

    $message = 'See the detailed test result artifact.'
    if ($null -ne $Item.PSObject.Properties['ErrorRecord'] -and @($Item.ErrorRecord).Count -gt 0) {
        $message = (@($Item.ErrorRecord | ForEach-Object {
                    if ($null -ne $_.PSObject.Properties['Exception'] -and $null -ne $_.Exception) {
                        [string]$_.Exception.Message
                    }
                    else {
                        [string]$_
                    }
                }) -join '; ')
    }
    [pscustomobject]@{
        Name    = [string]$Item.ExpandedName
        Message = ($message -replace '[\r\n]+', ' ')
    }
}

$failedBlocksCount = if ($null -ne $result.PSObject.Properties['FailedBlocksCount']) { [int]$result.FailedBlocksCount } else { 0 }
$failedBlocks = if ($null -ne $result.PSObject.Properties['FailedBlocks']) {
    @($result.FailedBlocks | Where-Object Result -eq 'Failed' | ForEach-Object { Get-FailureRecord -Item $_ })
}
else {
    @()
}
$summary = [pscustomobject]@{
    TotalCount            = [int]$result.TotalCount
    PassedCount           = [int]$result.PassedCount
    FailedCount           = [int]$result.FailedCount
    FailedContainersCount = [int]$result.FailedContainersCount
    FailedBlocksCount     = $failedBlocksCount
    Failed                = @($result.Tests | Where-Object Result -eq 'Failed' | ForEach-Object { Get-FailureRecord -Item $_ })
    FailedBlocks          = $failedBlocks
}
$summary | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $SummaryPath -Encoding utf8
