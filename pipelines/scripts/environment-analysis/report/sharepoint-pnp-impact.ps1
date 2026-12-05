function Add-AnalysisSharePointPnpReportSection {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][AllowEmptyCollection()][AllowEmptyString()][System.Collections.Generic.List[string]]$Lines,
        [Parameter(Mandatory)]$Report
    )

    $impact = $Report.DeploymentImpact.SharePointPnP
    $Lines.Add('')
    $Lines.Add('### SharePoint templates')
    $Lines.Add('')
    $assessment = Get-AnalysisReportStatusLabel -Status ([string]$impact.Status)
    $Lines.Add("Assessment: **$assessment**. Template files are listed, but this report does not connect to SharePoint or compare site contents.")
    $Lines.Add('')
    if ($impact.Status -eq 'NotConfigured') {
        $Lines.Add('No SharePoint template folders are configured.')
        return
    }

    $templates = @(
        foreach ($set in @($impact.Sets)) {
            foreach ($template in @($set.Templates)) {
                [pscustomobject]@{
                    Set    = [string]$set.Name
                    Path   = [string]$template.Path
                    Status = Get-AnalysisReportStatusLabel -Status ([string]$template.Status)
                }
            }
        }
    )
    $Lines.Add('| Template set | Template file | Status |')
    $Lines.Add('|---|---|---|')
    foreach ($template in $templates) {
        $Lines.Add("| $(ConvertTo-AnalysisMarkdownCell $template.Set) | $(ConvertTo-AnalysisMarkdownCell $template.Path) | $(ConvertTo-AnalysisMarkdownCell $template.Status) |")
    }
}
