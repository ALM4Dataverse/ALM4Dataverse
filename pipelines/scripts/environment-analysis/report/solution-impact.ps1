function Add-AnalysisSolutionReportSection {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][AllowEmptyCollection()][AllowEmptyString()][System.Collections.Generic.List[string]]$Lines,
        [Parameter(Mandatory)]$Report
    )

    $baselineId = [string]$Report.Builds.Baseline.Id
    if ([string]::IsNullOrWhiteSpace($baselineId)) { $baselineId = 'Not recorded' } else { $baselineId = "Build $baselineId" }
    $candidateId = [string]$Report.Builds.Candidate.Id
    if ([string]::IsNullOrWhiteSpace($candidateId)) { $candidateId = 'Not available' } else { $candidateId = "Build $candidateId" }
    $confirmedCount = [int]$Report.Drift.ConfirmedFindingCount
    $confirmedPhrase = if ($confirmedCount -eq 1) { '1 confirmed difference' } else { "$confirmedCount confirmed differences" }
    $driftSummary = switch ([string]$Report.Drift.Status) {
        'Assessed' { "**Assessed** - $confirmedPhrase" }
        'PartiallyAssessed' { "**Partially assessed** - $confirmedPhrase; some items could not be checked" }
        'NotAssessed' { '**Not assessed** - no last deployed build is recorded' }
        default { "**$($Report.Drift.Status)**" }
    }
    $dataCounts = $Report.DeploymentImpact.Data.Counts
    $dataChanges = [int]$dataCounts.Create + [int]$dataCounts.Update + [int]$dataCounts.Delete + [int]$dataCounts.Deactivate
    $infrastructureChanges = @($Report.DeploymentImpact.Infrastructure.Operations | Where-Object Operation -ne 'Unassessed').Count
    $securityChangeCounts = if ($null -ne $Report.DeploymentImpact.SecurityAssignments) {
        $Report.DeploymentImpact.SecurityAssignments.ChangeCounts
    }
    else {
        [pscustomobject]@{ Add = 0; Remove = 0; NoChange = 0 }
    }
    $securityChanges = [int]$securityChangeCounts.Add + [int]$securityChangeCounts.Remove
    $riskCount = [int]$Report.DeploymentImpact.PossibleRiskCount
    $riskPhrase = if ($riskCount -eq 1) { '1 possible solution change or issue' } else { "$riskCount possible solution changes or issues" }
    $dataPhrase = if ($dataChanges -eq 1) { '1 configured data change' } else { "$dataChanges configured data changes" }
    $infrastructurePhrase = if ($infrastructureChanges -eq 1) { '1 infrastructure change' } else { "$infrastructureChanges infrastructure changes" }
    $securityPhrase = if ($null -ne $Report.DeploymentImpact.SecurityAssignments -and
        [string]$Report.DeploymentImpact.SecurityAssignments.Status -eq 'Excluded') {
        'security assignments excluded'
    }
    elseif ($securityChanges -eq 1) {
        '1 security assignment change'
    }
    else {
        "$securityChanges security assignment changes"
    }
    $impactStatus = Get-AnalysisReportStatusLabel -Status ([string]$Report.DeploymentImpact.Status)
    $impactSummary = "**$impactStatus** - $riskPhrase; $dataPhrase; $securityPhrase; $infrastructurePhrase"

    $lines.Add("# PREVIEW: Environment comparison: $(ConvertTo-AnalysisMarkdownCell ([string]$Report.EnvironmentName))")
    $lines.Add('')
    $lines.Add('> [!WARNING]')
    $lines.Add('> **PREVIEW:** Environment Analysis is a preview feature. Results could be incomplete or incorrect. Verify important findings in the target environment before deployment.')
    $lines.Add('')
    $lines.Add("> Read-only comparison generated $($Report.GeneratedAtUtc). It does not import solutions or change Dataverse records.")
    $lines.Add('')
    $lines.Add('| Last deployed build | Proposed build | Environment drift | Deployment impact |')
    $lines.Add('|---|---|---|---|')
    $lines.Add("| $(ConvertTo-AnalysisMarkdownCell $baselineId) | $(ConvertTo-AnalysisMarkdownCell $candidateId) | $(ConvertTo-AnalysisMarkdownCell $driftSummary) | $(ConvertTo-AnalysisMarkdownCell $impactSummary) |")
    $lines.Add('')
    $lines.Add('**How to read this:** the proposed build is the latest successful build for the selected branch. Environment drift shows differences from the last deployed build. Deployment impact estimates what the proposed build may change; it does not simulate a solution import. Review items marked **Partially assessed** or **Not assessed** before deployment.')
    $lines.Add('')
    $lines.Add('## Environment drift')
    $lines.Add('')
    if ([string]$Report.Drift.Status -eq 'NotAssessed') {
        $lines.Add('No last deployed build is recorded, so the report could not check for environment drift.')
    }
    else {
        $lines.Add('Differences between the current environment and the last deployed build:')
        $lines.Add('')
        foreach ($solution in @($Report.Drift.Solutions)) {
            $lines.Add("### $(ConvertTo-AnalysisMarkdownCell ([string]$solution.Solution))")
            $lines.Add('')
            $findings = @($solution.ConfirmedFindings) + @($solution.PossibleRisks)
            if ($findings.Count -eq 0) {
                $lines.Add('No differences were found in the items the report could compare.')
            }
            else {
                $lines.Add('| Finding | What this means | Dataverse record |')
                $lines.Add('|---|---|---|')
                foreach ($finding in $findings) {
                    $recordLink = Get-AnalysisMarkdownRecordLink -Item $finding
                    $lines.Add("| $(ConvertTo-AnalysisMarkdownCell (Get-AnalysisFindingLabel -Finding $finding)) | $(ConvertTo-AnalysisMarkdownCell (Get-AnalysisFindingDescription -Finding $finding)) | $recordLink |")
                }
            }
            $lines.Add('')
        }
    }
    $lines.Add('## Deployment impact')
    $lines.Add('')
    $lines.Add('Possible effects of deploying the proposed build to this environment:')
    $lines.Add('')
    if ([string]$Report.DeploymentImpact.Status -eq 'NotAssessed') {
        $lines.Add('No configured solution package was available, so the report could not assess deployment impact.')
    }
    else {
        foreach ($solution in @($Report.DeploymentImpact.Solutions)) {
            $lines.Add("### $(ConvertTo-AnalysisMarkdownCell ([string]$solution.Solution))")
            $lines.Add('')
            $packageKindProperty = $solution.PSObject.Properties['PackageKind']
            $packagePathProperty = $solution.PSObject.Properties['PackagePath']
            $packageKind = if ($null -ne $packageKindProperty) { [string]$packageKindProperty.Value } else { '' }
            $packagePath = if ($null -ne $packagePathProperty) { [string]$packagePathProperty.Value } else { '' }
            if (-not [string]::IsNullOrWhiteSpace($packageKind) -or -not [string]::IsNullOrWhiteSpace($packagePath)) {
                $packageText = if (-not [string]::IsNullOrWhiteSpace($packageKind)) { "**$packageKind**" } else { '**Unknown**' }
                if (-not [string]::IsNullOrWhiteSpace($packagePath)) {
                    $packageText += " (``$packagePath``)"
                }
                $lines.Add("Deployment selects the $packageText package.")
                $lines.Add('')
            }
            if (@($solution.PossibleRisks).Count -eq 0) {
                $lines.Add('No possible solution changes or issues were identified in the available package comparison.')
            }
            else {
                $lines.Add('| Potential change | What this means |')
                $lines.Add('|---|---|')
                foreach ($risk in @($solution.PossibleRisks)) {
                    $lines.Add("| $(ConvertTo-AnalysisMarkdownCell (Get-AnalysisFindingLabel -Finding $risk)) | $(ConvertTo-AnalysisMarkdownCell (Get-AnalysisFindingDescription -Finding $risk)) |")
                }
            }
            $lines.Add('')
        }
    }

}