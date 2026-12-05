function Add-AnalysisDataReportSection {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][AllowEmptyCollection()][AllowEmptyString()][System.Collections.Generic.List[string]]$Lines,
        [Parameter(Mandatory)]$Report
    )
$dataImpact = $Report.DeploymentImpact.Data
    $dataCounts = $dataImpact.Counts
    $lines.Add('### Configuration data')
    $lines.Add('')
    if ([string]$dataImpact.Status -eq 'NotConfigured') {
        $lines.Add('No configuration data is set up for deployment.')
    }
    else {
        $assessment = Get-AnalysisReportStatusLabel -Status ([string]$dataImpact.Status)
        $lines.Add("Assessment: **$assessment**. The report shows record identifiers and changed column names, but not other record values.")
        $lines.Add('')
        $lines.Add('| Create | Update | Delete | Deactivate | Not assessed |')
        $lines.Add('|---:|---:|---:|---:|---:|')
        $lines.Add("| $($dataCounts.Create) | $($dataCounts.Update) | $($dataCounts.Delete) | $($dataCounts.Deactivate) | $($dataCounts.Unassessed) |")
        $lines.Add('')
        $dataOperations = @($dataImpact.Operations)
        if ($dataOperations.Count -eq 0) {
            $lines.Add('No configuration data changes were identified.')
        }
        else {
            $lines.Add('| Change | Table | Record | Changed columns | Found in | Details | Target record |')
            $lines.Add('|---|---|---|---|---|---|---|')
            foreach ($operation in $dataOperations) {
                $changedColumns = @($operation.ChangedColumns) -join ', '
                $recordLink = Get-AnalysisMarkdownRecordLink -Item $operation
                $operationLabel = if ([string]$operation.Operation -eq 'Unassessed') { 'Not assessed' } else { [string]$operation.Operation }
                $source = Get-AnalysisReportSourceLabel -Source ([string]$operation.Source)
                $reason = if ([string]::IsNullOrWhiteSpace([string]$operation.Reason)) { '-' } else { [string]$operation.Reason }
                $lines.Add("| $(ConvertTo-AnalysisMarkdownCell $operationLabel) | $(ConvertTo-AnalysisMarkdownCell ([string]$operation.Table)) | $(ConvertTo-AnalysisMarkdownCell ([string]$operation.Record)) | $(ConvertTo-AnalysisMarkdownCell $changedColumns) | $(ConvertTo-AnalysisMarkdownCell $source) | $(ConvertTo-AnalysisMarkdownCell $reason) | $recordLink |")
            }
        }
    }
    $lines.Add('')

}