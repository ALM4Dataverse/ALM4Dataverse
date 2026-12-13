param(
    [Parameter(Mandatory)][string]$ReportDirectory,
    [Parameter()][string]$ArtifactName = 'playwright-report'
)

# Adds a short, consistent pointer to the uploaded interactive Playwright report.
# The path is relative to the workspace so callers can pass the same location they
# upload. Missing reports and non-GitHub hosts are ignored rather than failing a job.
if ([string]::IsNullOrWhiteSpace($env:GITHUB_STEP_SUMMARY)) {
    return
}

$root = if ([System.IO.Path]::IsPathRooted($ReportDirectory)) {
    $ReportDirectory
}
else {
    Join-Path $env:GITHUB_WORKSPACE $ReportDirectory
}
if (-not (Test-Path -LiteralPath $root -PathType Container)) {
    return
}

$stages = @(
    Get-ChildItem -LiteralPath $root -Directory -ErrorAction SilentlyContinue |
        Select-Object -ExpandProperty Name |
        Sort-Object
)
$runUrl = "$env:GITHUB_SERVER_URL/$env:GITHUB_REPOSITORY/actions/runs/$env:GITHUB_RUN_ID#artifacts"
$lines = @(
    '## Playwright UI tests'
    ''
    "The interactive Playwright HTML report and traces are attached as the ``$ArtifactName`` artifact."
    ''
)
if ($stages.Count -gt 0) {
    $lines += "- Stages: $($stages -join ', ')"
    $lines += "- Download the artifact, extract it and open the report for the stage you need, for example ``$($stages[0])/index.html``."
}
$lines += "- [Open this run's artifacts]($runUrl)"
$lines += ''
Add-Content -LiteralPath $env:GITHUB_STEP_SUMMARY -Value $lines
