function Get-AnalysisMarkdownSummary {
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)]$Report)

    $lines = [System.Collections.Generic.List[string]]::new()
    Add-AnalysisSolutionReportSection -Lines $lines -Report $Report
    Add-AnalysisD365AppsReportSection -Lines $lines -Report $Report
    Add-AnalysisDataReportSection -Lines $lines -Report $Report
    Add-AnalysisSettingsReportSection -Lines $lines -Report $Report
    Add-AnalysisRuntimeValueReportSection -Lines $lines -Report $Report
    Add-AnalysisSecurityAssignmentReportSection -Lines $lines -Report $Report
    Add-AnalysisPreflightReportSection -Lines $lines -Report $Report
    Add-AnalysisPowerPagesReportSection -Lines $lines -Report $Report
    Add-AnalysisCodeAppReportSection -Lines $lines -Report $Report
    Add-AnalysisDeploymentHookReportSection -Lines $lines -Report $Report
    Add-AnalysisSolutionComponentReportSection -Lines $lines -Report $Report
    Add-AnalysisInfrastructureReportSection -Lines $lines -Report $Report
    Add-AnalysisSharePointPnpReportSection -Lines $lines -Report $Report
    Add-AnalysisFabricReportSection -Lines $lines -Report $Report
    Add-AnalysisUnmanagedCleanupReportSection -Lines $lines -Report $Report
    Add-AnalysisConfiguredItemsReportSection -Lines $lines -Report $Report
    $lines.Add('')
    $lines.Add('For more detail, download the JSON report: `environment-analysis-report.json`.')
    return $lines -join "`n"
}