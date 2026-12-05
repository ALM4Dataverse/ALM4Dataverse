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
$driftProperty = if ($null -ne $report) { $report.PSObject.Properties['Drift'] } else { $null }
if ($null -eq $driftProperty -or $null -eq $driftProperty.Value) {
    throw "Environment analysis report does not include Drift.ConfirmedFindingCount: $ReportPath"
}

$findingCountProperty = $driftProperty.Value.PSObject.Properties['ConfirmedFindingCount']
if ($null -eq $findingCountProperty -or $null -eq $findingCountProperty.Value) {
    throw "Environment analysis report does not include Drift.ConfirmedFindingCount: $ReportPath"
}

$confirmedFindingCount = [int]$findingCountProperty.Value
if ($confirmedFindingCount -lt 0) {
    throw "Environment analysis report has an invalid confirmed drift count: $confirmedFindingCount"
}
if ($confirmedFindingCount -gt 0) {
    throw "Environment analysis detected $confirmedFindingCount confirmed drift finding(s). Review the environment analysis report before deploying."
}

Write-Host 'No confirmed environment drift was detected.'
