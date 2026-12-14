function Add-AnalysisDeploymentHookReportSection {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][AllowEmptyCollection()][AllowEmptyString()][System.Collections.Generic.List[string]]$Lines,
        [Parameter(Mandatory)]$Report
    )
    $hooks = $Report.DeploymentImpact.Hooks
    $lines.Add('')
    $lines.Add('### Deployment hooks')
    $lines.Add('')
    $assessment = Get-AnalysisReportStatusLabel -Status ([string]$hooks.Status)
    $lines.Add("Assessment: **$assessment**. Configured hook files are compared by content between the last deployed build and the proposed build. Hook effects are **not assessed**: the report never runs hook code and cannot know what it would change.")
    $lines.Add('')
    if ([string]$hooks.Status -eq 'NotConfigured') {
        $lines.Add('No deployment hooks are configured.')
    }
    elseif ([string]$hooks.Status -eq 'NotAssessed') {
        $reason = if ([string]::IsNullOrWhiteSpace([string]$hooks.Reason)) { 'No last deployed build is recorded, so hook file changes cannot be checked.' } else { [string]$hooks.Reason }
        $lines.Add($reason)
    }
    else {
        $operations = @($hooks.Operations)
        if ($operations.Count -eq 0) {
            $lines.Add('No configured deployment hook file changes were identified. This does not mean the hooks have no effect when they run.')
        }
        else {
            $lines.Add('| Change | Hook point | Hook file | Effect |')
            $lines.Add('|---|---|---|---|')
            foreach ($operation in $operations) {
                $changeLabel = switch ([string]$operation.Change) {
                    'Added' { 'Added' }
                    'Changed' { 'Changed' }
                    'Removed' { 'Removed' }
                    default { 'Not assessed' }
                }
                $effect = if ([string]::IsNullOrWhiteSpace([string]$operation.Reason)) { 'Unknown' } else { [string]$operation.Reason }
                $lines.Add("| $(ConvertTo-AnalysisMarkdownCell $changeLabel) | $(ConvertTo-AnalysisMarkdownCell ([string]$operation.HookType)) | $(ConvertTo-AnalysisMarkdownCell ([string]$operation.Path)) | $(ConvertTo-AnalysisMarkdownCell $effect) |")
            }
        }
    }
    $lines.Add('')
}
