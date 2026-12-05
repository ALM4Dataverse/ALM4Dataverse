function Add-AnalysisSettingsReportSection {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][AllowEmptyCollection()][AllowEmptyString()][System.Collections.Generic.List[string]]$Lines,
        [Parameter(Mandatory)]$Report
    )
$settingsImpact = $Report.DeploymentImpact.Settings
    $lines.Add('### Environment settings')
    $lines.Add('')
    $assessment = Get-AnalysisReportStatusLabel -Status ([string]$settingsImpact.Status)
    $lines.Add("Assessment: **$assessment**. Setting values are never included in the report. When both pre- and post-deployment settings are available, the post-deployment settings are used.")
    $lines.Add('')
    $settingOperations = @($settingsImpact.Operations)
    if ($settingOperations.Count -eq 0) {
        $lines.Add('No configured setting changes were identified.')
    }
    else {
        $lines.Add('| Setting type | Change | Setting | Defined in | Details |')
        $lines.Add('|---|---|---|---|---|')
        foreach ($operation in $settingOperations) {
            $typeLabel = Get-AnalysisConfiguredItemTypeLabel -Type ([string]$operation.Type)
            $operationLabel = if ([string]$operation.Operation -eq 'Unassessed') { 'Not assessed' } else { [string]$operation.Operation }
            $reason = if ([string]::IsNullOrWhiteSpace([string]$operation.Reason)) { '-' } else { [string]$operation.Reason }
            $lines.Add("| $(ConvertTo-AnalysisMarkdownCell $typeLabel) | $(ConvertTo-AnalysisMarkdownCell $operationLabel) | $(ConvertTo-AnalysisMarkdownCell ([string]$operation.Name)) | $(ConvertTo-AnalysisMarkdownCell ([string]$operation.Source)) | $(ConvertTo-AnalysisMarkdownCell $reason) |")
        }
    }

}