function Add-AnalysisFabricReportSection {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][AllowEmptyCollection()][AllowEmptyString()][System.Collections.Generic.List[string]]$Lines,
        [Parameter(Mandatory)]$Report
    )

    $impact = $Report.DeploymentImpact.Fabric
    $Lines.Add('')
    $Lines.Add('### Power BI and Fabric workspaces')
    $Lines.Add('')
    $assessment = Get-AnalysisReportStatusLabel -Status ([string]$impact.Status)
    $Lines.Add("Assessment: **$assessment**. Workspace item folders are listed, but this report does not connect to Fabric or compare workspace definitions.")
    $Lines.Add('')
    if ($impact.Status -eq 'NotConfigured') {
        $Lines.Add('No Fabric workspaces are configured.')
        return
    }

    $Lines.Add('| Workspace | Path | Item types | Items | Status |')
    $Lines.Add('|---|---|---|---|---|')
    foreach ($workspace in @($impact.Workspaces)) {
        $itemNames = @($workspace.Items | ForEach-Object { [string]$_.Name }) -join ', '
        $typeText = @($workspace.ItemTypes) -join ', '
        $Lines.Add("| $(ConvertTo-AnalysisMarkdownCell ([string]$workspace.Name)) | $(ConvertTo-AnalysisMarkdownCell ([string]$workspace.Path)) | $(ConvertTo-AnalysisMarkdownCell $typeText) | $(ConvertTo-AnalysisMarkdownCell $itemNames) | $(ConvertTo-AnalysisMarkdownCell (Get-AnalysisReportStatusLabel -Status ([string]$workspace.Status))) |")
    }
}
