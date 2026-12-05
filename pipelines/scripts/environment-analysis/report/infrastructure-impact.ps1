function Add-AnalysisInfrastructureReportSection {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][AllowEmptyCollection()][AllowEmptyString()][System.Collections.Generic.List[string]]$Lines,
        [Parameter(Mandatory)]$Report
    )

    $impact = $Report.DeploymentImpact.Infrastructure
    $Lines.Add('')
    $Lines.Add('### Infrastructure modules')
    $Lines.Add('')
    $assessment = Get-AnalysisReportStatusLabel -Status ([string]$impact.Status)
    $Lines.Add("Assessment: **$assessment**. Bicep checks what would change in Azure; Terraform creates a plan. Neither applies changes. Resource values and command output are not included.")
    $Lines.Add('')
    if ($impact.Status -eq 'NotConfigured') {
        $Lines.Add('No infrastructure modules are configured.')
        return
    }

    $operations = @($impact.Operations)
    if ($operations.Count -eq 0) {
        $Lines.Add('No infrastructure changes were identified by the plan.')
        return
    }
    $Lines.Add('| Module | Type | Operation | Resource | Explanation |')
    $Lines.Add('|---|---|---|---|---|')
    foreach ($operation in $operations) {
        $operationLabel = if ([string]$operation.Operation -eq 'Unassessed') { 'Not assessed' } else { [string]$operation.Operation }
        $reason = if ([string]::IsNullOrWhiteSpace([string]$operation.Reason)) { '-' } else { [string]$operation.Reason }
        $Lines.Add("| $(ConvertTo-AnalysisMarkdownCell ([string]$operation.Module)) | $(ConvertTo-AnalysisMarkdownCell ([string]$operation.Type)) | $(ConvertTo-AnalysisMarkdownCell $operationLabel) | $(ConvertTo-AnalysisMarkdownCell ([string]$operation.Resource)) | $(ConvertTo-AnalysisMarkdownCell $reason) |")
    }
}
