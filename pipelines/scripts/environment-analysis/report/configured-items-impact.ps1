function Add-AnalysisConfiguredItemsReportSection {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][AllowEmptyCollection()][AllowEmptyString()][System.Collections.Generic.List[string]]$Lines,
        [Parameter(Mandatory)]$Report
    )
    $configuredItems = @($Report.UnsupportedConfiguredComponents)
    if ($configuredItems.Count -eq 0) {
        return
    }
    $lines.Add('')
    $lines.Add('## Other configured items')
    $lines.Add('')
    $lines.Add('These configured items and deployment behaviors could not be fully compared. The reason is shown for each one.')
    $lines.Add('')
    $lines.Add('| Type | Configuration path | Configured item | Why it could not be compared |')
    $lines.Add('|---|---|---|---|')
    foreach ($item in $configuredItems) {
        $typeLabel = Get-AnalysisConfiguredItemTypeLabel -Type ([string]$item.Type)
        $lines.Add("| $(ConvertTo-AnalysisMarkdownCell $typeLabel) | $(ConvertTo-AnalysisMarkdownCell ([string]$item.ConfigPath)) | $(ConvertTo-AnalysisMarkdownCell ([string]$item.Name)) | $(ConvertTo-AnalysisMarkdownCell ([string]$item.Reason)) |")
    }
    $lines.Add('')
}