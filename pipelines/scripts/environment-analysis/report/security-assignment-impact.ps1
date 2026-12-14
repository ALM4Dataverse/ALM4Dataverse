function Add-AnalysisSecurityAssignmentReportSection {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][AllowEmptyCollection()][AllowEmptyString()][System.Collections.Generic.List[string]]$Lines,
        [Parameter(Mandatory)]$Report
    )

    $impact = $Report.DeploymentImpact.SecurityAssignments
    if ($null -eq $impact) {
        return
    }
    $lines.Add('')
    $lines.Add('### Security assignments')
    $lines.Add('')

    if ([string]$impact.Status -eq 'Excluded') {
        $lines.Add('Assessment: **Excluded**.')
        $lines.Add("These assignments are skipped in this environment by pattern \`$($impact.ExcludedBy)\`.")
        return
    }

    $assessment = Get-AnalysisReportStatusLabel -Status ([string]$impact.Status)
    if ([string]$impact.Status -eq 'NotConfigured') {
        $lines.Add("Assessment: **$assessment**. No security assignments are configured.")
        return
    }

    $adds = [int]$impact.ChangeCounts.Add
    $removes = [int]$impact.ChangeCounts.Remove
    $unchanged = [int]$impact.ChangeCounts.NoChange
    $lines.Add("Assessment: **$assessment**. $adds addition(s), $removes removal(s), $unchanged unchanged.")

    $changeRows = @(
        foreach ($rule in @($impact.Rules)) {
            foreach ($change in @($rule.Changes)) {
                if ([string]$change.Action -eq 'NoChange') { continue }
                [pscustomobject]@{
                    Action    = [string]$change.Action
                    Rule      = "#$($rule.Sequence) $($rule.Mode)"
                    Principal = "$($rule.PrincipalType): $($rule.PrincipalName)"
                    Scope     = if ([string]$rule.Type -eq 'SecurityRole') { [string]$rule.RoleBusinessUnit } else { '-' }
                    Details   = [string]$change.Name
                    Target    = if ([string]::IsNullOrWhiteSpace([string]$rule.PrincipalUrl)) { '-' } else { "[Open in Dataverse]($($rule.PrincipalUrl))" }
                }
            }
        }
    )
    if ($changeRows.Count -eq 0) {
        $lines.Add('No security assignment changes were identified.')
    }
    else {
        $lines.Add('| Change | Rule | Principal | Scope | Details | Target |')
        $lines.Add('|---|---|---|---|---|---|')
        foreach ($row in $changeRows) {
            $lines.Add("| $(ConvertTo-AnalysisMarkdownCell $row.Action) | $(ConvertTo-AnalysisMarkdownCell $row.Rule) | $(ConvertTo-AnalysisMarkdownCell $row.Principal) | $(ConvertTo-AnalysisMarkdownCell $row.Scope) | $(ConvertTo-AnalysisMarkdownCell $row.Details) | $($row.Target) |")
        }
    }

    $unassessed = @($impact.Rules | Where-Object { $_.Status -ne 'Assessed' })
    if ($unassessed.Count -gt 0) {
        $lines.Add('')
        $lines.Add('These rules could not be assessed. Deployment would fail until they are corrected.')
        $lines.Add('')
        $lines.Add('| Rule | Principal | Reason |')
        $lines.Add('|---|---|---|')
        foreach ($rule in $unassessed) {
            $lines.Add("| $(ConvertTo-AnalysisMarkdownCell "#$($rule.Sequence) $($rule.Mode)") | $(ConvertTo-AnalysisMarkdownCell "$($rule.PrincipalType): $($rule.PrincipalName)") | $(ConvertTo-AnalysisMarkdownCell ([string]$rule.Reason)) |")
        }
    }

    $lines.Add('')
    $lines.Add('Only direct assignments are compared. Roles inherited from team membership are not included. Replace entries are scoped to their role business unit.')
}
