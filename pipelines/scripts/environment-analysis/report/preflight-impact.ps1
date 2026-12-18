function Add-AnalysisPreflightReportSection {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][AllowEmptyCollection()][AllowEmptyString()][System.Collections.Generic.List[string]]$Lines,
        [Parameter(Mandatory)]$Report
    )

    $preflight = if ($null -ne $Report.PSObject.Properties['DeploymentPreflight']) { $Report.DeploymentPreflight } else { $null }
    if ($null -eq $preflight) { return }
    $lines.Add('')
    $lines.Add('## Deployment preflight')
    $lines.Add('')
    $statusLabel = Get-AnalysisReportStatusLabel -Status ([string]$preflight.Status)
    $lines.Add("Assessment: **$statusLabel**. Deployment preflight results are a read-only check of the proposed build and target environment. COMPARE does not create a deployment attempt, receipt, tag or backup checkpoint, and a passing result does not guarantee deployment success.")
    $lines.Add('')
    $findings = @($preflight.Findings | Where-Object { $_.Status -notin @('Passed', 'Skipped') })
    if ([string]$preflight.Status -eq 'NotConfigured') {
        $lines.Add('Deployment preflight is disabled by configuration, so COMPARE did not assess preflight checks.')
    }
    elseif ($findings.Count -eq 0) {
        $lines.Add('No preflight warnings or blockers were reported.')
    }
    else {
        $lines.Add('| Status | Check | Category | Finding | Remediation |')
        $lines.Add('|---|---|---|---|---|')
        foreach ($finding in $findings) {
            $lines.Add("| $(ConvertTo-AnalysisMarkdownCell ([string]$finding.Status)) | $(ConvertTo-AnalysisMarkdownCell ([string]$finding.Id)) | $(ConvertTo-AnalysisMarkdownCell ([string]$finding.Category)) | $(ConvertTo-AnalysisMarkdownCell ([string]$finding.Message)) | $(ConvertTo-AnalysisMarkdownCell ([string]$finding.Remediation)) |")
        }
    }
    if ($preflight.BackupConfigured) {
        $lines.Add('')
        $lines.Add('A backup checkpoint is configured for this environment. COMPARE does not check backup permissions or create a checkpoint; DEPLOY checks the permission before changing the target.')
    }
    $lines.Add('')
}
