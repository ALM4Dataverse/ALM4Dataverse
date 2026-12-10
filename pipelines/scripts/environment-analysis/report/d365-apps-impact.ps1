function Add-AnalysisD365AppsReportSection {
    <#
    .SYNOPSIS
        Adds Dynamics 365 app drift and deployment impact to the Markdown report.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][AllowEmptyCollection()][AllowEmptyString()][System.Collections.Generic.List[string]]$Lines,
        [Parameter(Mandatory)]$Report
    )

    $drift = $null
    if ($Report.PSObject.Properties['Drift'] -and $Report.Drift.PSObject.Properties['D365Apps']) {
        $drift = $Report.Drift.D365Apps
    }
    $impact = $null
    if ($Report.PSObject.Properties['DeploymentImpact'] -and $Report.DeploymentImpact.PSObject.Properties['D365Apps']) {
        $impact = $Report.DeploymentImpact.D365Apps
    }

    $Lines.Add('')
    $Lines.Add('### Dynamics 365 apps')
    $Lines.Add('')

    $driftStatus = if ($null -ne $drift) { [string]$drift.Status } else { 'NotConfigured' }
    $Lines.Add("Drift assessment: **$(Get-AnalysisReportStatusLabel -Status $driftStatus)**.")
    if ($driftStatus -in @('NotAssessed', 'PartiallyAssessed') -and
        -not [string]::IsNullOrWhiteSpace([string]$drift.Reason)) {
        $Lines.Add("Details: $(ConvertTo-AnalysisMarkdownCell ([string]$drift.Reason))")
    }
    $driftRows = @()
    if ($null -ne $drift) {
        $driftRows = @($drift.Operations | Where-Object { $_.Operation -in @('Missing', 'BelowMinimum', 'Unassessed') })
    }
    if ($driftRows.Count -eq 0) {
        if ($driftStatus -eq 'NotConfigured') {
            $Lines.Add('No app minimum versions were recorded for the last deployment.')
        }
        elseif ($driftStatus -eq 'Assessed') {
            $Lines.Add('No Dynamics 365 app version drift was identified.')
        }
    }
    else {
        $Lines.Add('')
        $Lines.Add('| App package | Required minimum | Installed version | Drift | Details |')
        $Lines.Add('|---|---:|---:|---|---|')
        foreach ($finding in $driftRows) {
            $currentVersion = if ([string]::IsNullOrWhiteSpace([string]$finding.CurrentVersion)) { 'Not installed' } else { [string]$finding.CurrentVersion }
            $Lines.Add("| $(ConvertTo-AnalysisMarkdownCell ([string]$finding.UniqueName)) | $(ConvertTo-AnalysisMarkdownCell ([string]$finding.MinimumVersion)) | $(ConvertTo-AnalysisMarkdownCell $currentVersion) | $(ConvertTo-AnalysisMarkdownCell ([string]$finding.Operation)) | $(ConvertTo-AnalysisMarkdownCell ([string]$finding.Reason)) |")
        }
    }

    $impactStatus = if ($null -ne $impact) { [string]$impact.Status } else { 'NotConfigured' }
    $Lines.Add('')
    $Lines.Add("Deployment impact assessment: **$(Get-AnalysisReportStatusLabel -Status $impactStatus)**.")
    $impactOperations = @()
    if ($null -ne $impact) {
        $impactOperations = @($impact.Operations)
    }
    if ($impactOperations.Count -eq 0) {
        $Lines.Add('No Dynamics 365 app minimum versions are configured.')
    }
    else {
        $Lines.Add('')
        $Lines.Add('| App package | Required minimum | Installed version | Available version | Deployment action | Details |')
        $Lines.Add('|---|---:|---:|---:|---|---|')
        foreach ($operation in $impactOperations) {
            $currentVersion = if ([string]::IsNullOrWhiteSpace([string]$operation.CurrentVersion)) { '-' } else { [string]$operation.CurrentVersion }
            $availableVersion = if ([string]::IsNullOrWhiteSpace([string]$operation.AvailableVersion)) { '-' } else { [string]$operation.AvailableVersion }
            $action = if ([string]$operation.Operation -eq 'Unassessed') { 'Not assessed' } else { [string]$operation.Operation }
            $Lines.Add("| $(ConvertTo-AnalysisMarkdownCell ([string]$operation.UniqueName)) | $(ConvertTo-AnalysisMarkdownCell ([string]$operation.MinimumVersion)) | $(ConvertTo-AnalysisMarkdownCell $currentVersion) | $(ConvertTo-AnalysisMarkdownCell $availableVersion) | $(ConvertTo-AnalysisMarkdownCell $action) | $(ConvertTo-AnalysisMarkdownCell ([string]$operation.Reason)) |")
        }
    }
}
