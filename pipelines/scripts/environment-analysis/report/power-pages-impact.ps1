function Add-AnalysisPowerPagesReportSection {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][AllowEmptyCollection()][AllowEmptyString()][System.Collections.Generic.List[string]]$Lines,
        [Parameter(Mandatory)]$Report
    )
$siteImpact = $Report.DeploymentImpact.Sites
    $lines.Add('')
    $lines.Add('### Power Pages sites')
    $lines.Add('')
    $assessment = Get-AnalysisReportStatusLabel -Status ([string]$siteImpact.Status)
    $lines.Add("Assessment: **$assessment**. Site files are downloaded and compared without making changes. The report lists file paths, but not file contents or site IDs. Deletions listed by a classic site are marked not assessed because the affected records cannot yet be identified.")
    $lines.Add('')
    $siteOperations = @($siteImpact.Operations)
    if ($siteOperations.Count -eq 0) {
        $lines.Add('No configured Power Pages site changes were identified.')
    }
    else {
        $lines.Add('| Type | Change | Site | File path | Details |')
        $lines.Add('|---|---|---|---|---|')
        foreach ($operation in $siteOperations) {
            $typeLabel = Get-AnalysisConfiguredItemTypeLabel -Type ([string]$operation.Type)
            $operationLabel = if ([string]$operation.Operation -eq 'Unassessed') { 'Not assessed' } else { [string]$operation.Operation }
            $reason = if ([string]::IsNullOrWhiteSpace([string]$operation.Reason)) { '-' } else { [string]$operation.Reason }
            $lines.Add("| $(ConvertTo-AnalysisMarkdownCell $typeLabel) | $(ConvertTo-AnalysisMarkdownCell $operationLabel) | $(ConvertTo-AnalysisMarkdownCell ([string]$operation.Name)) | $(ConvertTo-AnalysisMarkdownCell ([string]$operation.Path)) | $(ConvertTo-AnalysisMarkdownCell $reason) |")
        }
    }

}