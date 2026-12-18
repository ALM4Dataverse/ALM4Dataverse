param(
    [Parameter(Mandatory)][string]$ReportDirectory,
    [Parameter()][string]$ArtifactName = 'playwright-report',
    [Parameter()][string]$ResultsDirectory = ''
)

# Adds a short, consistent test summary and pointer to the uploaded interactive
# Playwright report. The path is relative to the workspace so callers can pass the
# same location they upload. Missing reports and non-GitHub hosts are ignored rather
# than failing a job.
if ([string]::IsNullOrWhiteSpace($env:GITHUB_STEP_SUMMARY)) {
    return
}

function Resolve-SummaryPath {
    param([Parameter(Mandatory)][string]$Path)
    if ([System.IO.Path]::IsPathRooted($Path)) {
        return $Path
    }
    return (Join-Path $env:GITHUB_WORKSPACE $Path)
}

$root = Resolve-SummaryPath -Path $ReportDirectory
if (-not (Test-Path -LiteralPath $root -PathType Container)) {
    return
}

$resultsRoot = if (-not [string]::IsNullOrWhiteSpace($ResultsDirectory)) {
    Resolve-SummaryPath -Path $ResultsDirectory
}
elseif ((Split-Path -Leaf $root) -ieq $ArtifactName) {
    $siblingName = if ($ArtifactName -ieq 'playwright-report') { 'playwright-results' } else { "$ArtifactName-results" }
    Join-Path (Split-Path -Parent $root) $siblingName
}
else {
    ''
}

$stages = [System.Collections.Generic.List[object]]::new()
if (Test-Path -LiteralPath (Join-Path $root 'index.html') -PathType Leaf) {
    $stages.Add([pscustomobject]@{
            Name        = 'report'
            ReportPath  = 'index.html'
            ResultsPath = if ([string]::IsNullOrWhiteSpace($resultsRoot)) { '' } else { Join-Path $resultsRoot 'results.xml' }
        })
}
else {
    $stageDirectories = @(Get-ChildItem -LiteralPath $root -Directory -ErrorAction SilentlyContinue | Sort-Object Name)
    foreach ($stageDirectory in $stageDirectories) {
        $stages.Add([pscustomobject]@{
                Name        = $stageDirectory.Name
                ReportPath  = "$($stageDirectory.Name)/index.html"
                ResultsPath = if ([string]::IsNullOrWhiteSpace($resultsRoot)) { '' } else { Join-Path (Join-Path $resultsRoot $stageDirectory.Name) 'results.xml' }
            })
    }
}

$stageSummaries = [System.Collections.Generic.List[object]]::new()
$failedTests = [System.Collections.Generic.List[string]]::new()
foreach ($stage in $stages) {
    $summary = [ordered]@{
        Name        = $stage.Name
        ReportPath  = $stage.ReportPath
        HasResults  = $false
        Result      = 'Report only'
        Tests       = $null
        Passed      = $null
        Failed      = $null
        Skipped     = $null
        Errors      = $null
        Duration    = $null
    }
    if (-not [string]::IsNullOrWhiteSpace($stage.ResultsPath) -and (Test-Path -LiteralPath $stage.ResultsPath -PathType Leaf)) {
        try {
            [xml]$resultsXml = Get-Content -LiteralPath $stage.ResultsPath -Raw
            $document = $resultsXml.SelectSingleNode('/testsuites')
            if ($null -eq $document) {
                $document = $resultsXml.SelectSingleNode('/testsuite')
            }
            if ($null -ne $document) {
                $tests = [int]$document.GetAttribute('tests')
                $failures = [int]$document.GetAttribute('failures')
                $errors = [int]$document.GetAttribute('errors')
                $skipped = [int]$document.GetAttribute('skipped')
                $durationValue = [double]::Parse($document.GetAttribute('time'), [System.Globalization.CultureInfo]::InvariantCulture)
                $passed = [Math]::Max(0, $tests - $failures - $errors - $skipped)
                $summary.HasResults = $true
                $summary.Tests = $tests
                $summary.Passed = $passed
                $summary.Failed = $failures
                $summary.Skipped = $skipped
                $summary.Errors = $errors
                $summary.Duration = if ($durationValue -ge 60) { '{0:0.0}m' -f ($durationValue / 60) } else { '{0:0.0}s' -f $durationValue }
                $summary.Result = if ($failures -gt 0) { 'Failed' } elseif ($errors -gt 0) { 'Error' } else { 'Passed' }
                foreach ($case in @($resultsXml.SelectNodes('//testcase'))) {
                    $failureNode = $case.SelectSingleNode('failure')
                    $errorNode = $case.SelectSingleNode('error')
                    if ($null -eq $failureNode -and $null -eq $errorNode) {
                        continue
                    }
                    $suiteLabel = ''
                    $parentNode = $case.ParentNode
                    while ($null -ne $parentNode) {
                        if ($parentNode.NodeType -eq [System.Xml.XmlNodeType]::Element -and $parentNode.Name -eq 'testsuite') {
                            $suiteLabel = [string]$parentNode.GetAttribute('name')
                            break
                        }
                        $parentNode = $parentNode.ParentNode
                    }
                    if ([string]::IsNullOrWhiteSpace($suiteLabel)) {
                        $suiteLabel = [string]$case.GetAttribute('classname')
                    }
                    $caseName = [string]$case.GetAttribute('name')
                    $fullName = if ([string]::IsNullOrWhiteSpace($suiteLabel)) { $caseName } else { "$suiteLabel > $caseName" }
                    $failure = if ($null -ne $failureNode) { $failureNode } else { $errorNode }
                    $detail = [string]$failure.GetAttribute('message')
                    if ([string]::IsNullOrWhiteSpace($detail)) {
                        $detail = ([string]$failure.InnerText).Trim()
                    }
                    $detail = (($detail -replace '\s+', ' ').Trim())
                    if ($detail.Length -gt 160) {
                        $detail = $detail.Substring(0, 157) + '...'
                    }
                    $entry = '`{0}` > `{1}`' -f $stage.Name, (($fullName -replace '\|', '\|'))
                    if (-not [string]::IsNullOrWhiteSpace($detail)) {
                        $entry += ": $detail"
                    }
                    $failedTests.Add($entry)
                }
            }
        }
        catch {
            $summary.Result = 'Unreadable results'
        }
    }
    $stageSummaries.Add([pscustomobject]$summary)
}

$runUrl = "$env:GITHUB_SERVER_URL/$env:GITHUB_REPOSITORY/actions/runs/$env:GITHUB_RUN_ID#artifacts"
$lines = @(
    '## Playwright UI tests'
    ''
)
if ($stageSummaries.Count -gt 0) {
    $lines += '| Stage | Result | Tests | Passed | Failed | Skipped | Duration |'
    $lines += '| --- | --- | --- | --- | --- | --- | --- |'
    foreach ($summary in $stageSummaries) {
        if ($summary.HasResults) {
            $lines += "| $($summary.Name) | $($summary.Result) | $($summary.Tests) | $($summary.Passed) | $($summary.Failed) | $($summary.Skipped) | $($summary.Duration) |"
        }
        else {
            $lines += "| $($summary.Name) | $($summary.Result) | - | - | - | - | - |"
        }
    }
    $lines += ''
}
if ($failedTests.Count -gt 0) {
    $lines += '### Failed tests'
    $lines += ''
    foreach ($failedTest in $failedTests) {
        $lines += "- $failedTest"
    }
    $lines += ''
}
$lines += "The interactive Playwright HTML report and traces are attached as the ``$ArtifactName`` artifact."
if (-not [string]::IsNullOrWhiteSpace($resultsRoot) -and $ArtifactName -ieq 'playwright-report') {
    $lines[-1] = "The interactive Playwright HTML report and traces are attached as the ``$ArtifactName`` artifact, with JUnit XML in the ``playwright-results`` artifact."
}
$lines += ''
if ($stageSummaries.Count -gt 0) {
    $stageList = ($stageSummaries | ForEach-Object { $_.Name }) -join ', '
    $lines += "- Stages: $stageList"
    $lines += "- Download the artifact, extract it and open the report for the stage you need, for example ``$($stageSummaries[0].ReportPath)``."
}
$lines += "- [Open this run's artifacts]($runUrl)"
$lines += ''
Add-Content -LiteralPath $env:GITHUB_STEP_SUMMARY -Value $lines

Write-Host 'Playwright UI tests summary:'
foreach ($summary in $stageSummaries) {
    if ($summary.HasResults) {
        Write-Host "  $($summary.Name): $($summary.Result) - $($summary.Passed) passed, $($summary.Failed) failed, $($summary.Skipped) skipped"
    }
    else {
        Write-Host "  $($summary.Name): $($summary.Result)"
    }
}
if ($failedTests.Count -gt 0) {
    Write-Host '  Failed tests:'
    foreach ($failedTest in $failedTests) {
        Write-Host "  - $failedTest"
    }
}
