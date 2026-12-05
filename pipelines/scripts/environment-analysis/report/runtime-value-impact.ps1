function Add-AnalysisRuntimeValueReportSection {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][AllowEmptyCollection()][AllowEmptyString()][System.Collections.Generic.List[string]]$Lines,
        [Parameter(Mandatory)]$Report
    )
$runtimeImpact = $Report.DeploymentImpact.RuntimeValues
    $lines.Add('')
    $lines.Add('### Environment variables and connection references')
    $lines.Add('')
    $assessment = Get-AnalysisReportStatusLabel -Status ([string]$runtimeImpact.Status)
    $lines.Add("Assessment: **$assessment**. Environment variable values, connection IDs and secrets are compared privately and are never included in this report.")
    $lines.Add('')
    $runtimeOperations = @($runtimeImpact.Operations)
    if ($runtimeOperations.Count -eq 0) {
        if ([string]$runtimeImpact.Status -eq 'NotConfigured') {
            $lines.Add('No environment variable or connection reference values were provided for comparison.')
        }
        else {
            $lines.Add('No differences were found for the supplied environment variable and connection reference values.')
        }
    }
    else {
        $lines.Add('| Type | Operation | Schema name | Explanation |')
        $lines.Add('|---|---|---|---|')
        foreach ($operation in $runtimeOperations) {
            $typeLabel = Get-AnalysisConfiguredItemTypeLabel -Type ([string]$operation.Type)
            $operationLabel = if ([string]$operation.Operation -eq 'Unassessed') { 'Not assessed' } else { [string]$operation.Operation }
            $reason = if ([string]::IsNullOrWhiteSpace([string]$operation.Reason)) { '-' } else { [string]$operation.Reason }
            $lines.Add("| $(ConvertTo-AnalysisMarkdownCell $typeLabel) | $(ConvertTo-AnalysisMarkdownCell $operationLabel) | $(ConvertTo-AnalysisMarkdownCell ([string]$operation.Name)) | $(ConvertTo-AnalysisMarkdownCell $reason) |")
        }
    }

}