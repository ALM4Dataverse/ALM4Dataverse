function Add-AnalysisCodeAppReportSection {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][AllowEmptyCollection()][AllowEmptyString()][System.Collections.Generic.List[string]]$Lines,
        [Parameter(Mandatory)]$Report
    )
$codeApps = $Report.DeploymentImpact.CodeApps
    $lines.Add('')
    $lines.Add('### Code Apps')
    $lines.Add('')
    $assessment = Get-AnalysisReportStatusLabel -Status ([string]$codeApps.Status)
    $lines.Add("Assessment: **$assessment**. Code App files are compared with the current environment when an export is available; otherwise, they are compared with the last deployed build. The report says which comparison was used.")
    $lines.Add('')
    $codeAppOperations = @($codeApps.Operations)
    if ($codeAppOperations.Count -eq 0) {
        $lines.Add('No Code App file changes were identified.')
    }
    else {
        $lines.Add('| Change | Package file | Compared with | Details |')
        $lines.Add('|---|---|---|---|')
        foreach ($operation in $codeAppOperations) {
            $operationLabel = if ([string]$operation.Operation -eq 'Unassessed') { 'Not assessed' } else { [string]$operation.Operation }
            $basis = switch ([string]$operation.ComparisonBasis) {
                'Live target package' { 'Current environment' }
                'Last deployed BUILD package' { 'Last deployed build' }
                default { [string]$operation.ComparisonBasis }
            }
            $reason = if ([string]::IsNullOrWhiteSpace([string]$operation.Reason)) { '-' } else { [string]$operation.Reason }
            $lines.Add("| $(ConvertTo-AnalysisMarkdownCell $operationLabel) | $(ConvertTo-AnalysisMarkdownCell ([string]$operation.Path)) | $(ConvertTo-AnalysisMarkdownCell $basis) | $(ConvertTo-AnalysisMarkdownCell $reason) |")
        }
    }
    $lines.Add('')

}