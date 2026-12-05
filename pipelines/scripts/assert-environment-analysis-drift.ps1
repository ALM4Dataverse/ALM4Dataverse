<#
.SYNOPSIS
    Fails a COMPARE run when confirmed environment drift is reported.
.DESCRIPTION
    Reads the machine-readable report after it has been published. Deployment
    impact risks and unassessed drift are not treated as confirmed differences.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$ReportPath
)

$ErrorActionPreference = 'Stop'

if (-not (Test-Path -LiteralPath $ReportPath -PathType Leaf)) {
    throw "Environment analysis report was not created: $ReportPath"
}

$report = Get-Content -LiteralPath $ReportPath -Raw | ConvertFrom-Json
if ($null -eq $report -or
    $null -eq $report.Drift -or
    $null -eq $report.Drift.PSObject.Properties['ConfirmedFindingCount']) {
    throw "Environment analysis report does not include Drift.ConfirmedFindingCount: $ReportPath"
}

$confirmedFindingCount = [int]$report.Drift.ConfirmedFindingCount
if ($confirmedFindingCount -lt 0) {
    throw "Environment analysis report has an invalid confirmed drift count: $confirmedFindingCount"
}
if ($confirmedFindingCount -gt 0) {
    throw "Environment analysis detected $confirmedFindingCount confirmed drift finding(s). Review the environment analysis report before deploying."
}

Write-Host 'No confirmed environment drift was detected.'
