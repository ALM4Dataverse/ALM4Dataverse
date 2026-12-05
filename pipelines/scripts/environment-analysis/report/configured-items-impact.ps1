function Add-AnalysisConfiguredItemsReportSection {
    [CmdletBinding()]
    [OutputType([System.Collections.Generic.List[string]])]
    param(
        [Parameter(Mandatory)][AllowEmptyCollection()][AllowEmptyString()][System.Collections.Generic.List[string]]$Lines,
        [Parameter(Mandatory)]$Report
    )
$configuredItems = @($Report.UnsupportedConfiguredComponents)
    $lines.Add('')
    $lines.Add('## Other configured items')
    $lines.Add('')
    $lines.Add('These configured items could not be fully compared. The reason is shown for each one.')
    $lines.Add('')
    if ($configuredItems.Count -eq 0) {
        $lines.Add('No additional configured deployment items were found.')
    }
    else {
        $lines.Add('| Type | Configuration path | Configured item | Why it could not be compared |')
        $lines.Add('|---|---|---|---|')
        foreach ($item in $configuredItems) {
            $typeLabel = Get-AnalysisConfiguredItemTypeLabel -Type ([string]$item.Type)
            $lines.Add("| $(ConvertTo-AnalysisMarkdownCell $typeLabel) | $(ConvertTo-AnalysisMarkdownCell ([string]$item.ConfigPath)) | $(ConvertTo-AnalysisMarkdownCell ([string]$item.Name)) | $(ConvertTo-AnalysisMarkdownCell ([string]$item.Reason)) |")
        }
    }
    $lines.Add('')
    $lines
}