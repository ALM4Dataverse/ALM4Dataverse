function Add-AnalysisUnmanagedCleanupReportSection {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][AllowEmptyCollection()][AllowEmptyString()][System.Collections.Generic.List[string]]$Lines,
        [Parameter(Mandatory)]$Report
    )

    if (-not $Report.PSObject.Properties['DeploymentImpact'] -or
        -not $Report.DeploymentImpact.PSObject.Properties['UnmanagedCleanup']) {
        return
    }
    $preview = $Report.DeploymentImpact.UnmanagedCleanup
    $lines.Add('### Unmanaged component cleanup preview')
    $lines.Add('')
    $lines.Add('**PREVIEW:** This section plans stale unmanaged component cleanup without simulating an import or changing Dataverse. Review these items before choosing Remove or Delete.')
    $lines.Add('')
    $statusLabel = switch ([string]$preview.Status) {
        'Assessed' { '**Assessed**' }
        'PartiallyAssessed' { '**Partially assessed**' }
        'NotApplicable' { '**Not applicable**' }
        'NotConfigured' { '**Not configured**' }
        default { "**$($preview.Status)**" }
    }
    $lines.Add("Assessment: $statusLabel. Remove unlinks solution membership only; Delete also removes unshared components when a live delete operation resolves safely.")
    $lines.Add('')
    if (@($preview.Solutions).Count -eq 0) {
        $lines.Add('No candidate solutions were available for a cleanup preview.')
        return
    }
    foreach ($solution in @($preview.Solutions)) {
        $solutionStatus = switch ([string]$solution.Status) {
            'Assessed' { 'Assessed' }
            'PartiallyAssessed' { 'Partially assessed' }
            'NotApplicable' { 'Not applicable' }
            'NotAssessed' { 'Not assessed' }
            default { [string]$solution.Status }
        }
        $lines.Add("#### $(ConvertTo-AnalysisMarkdownCell ([string]$solution.Solution))")
        $lines.Add('')
        $targetText = if ($solution.TargetManaged) { 'managed target solution (cleanup not applicable)' } elseif ($solution.TargetInstalled) { 'unmanaged target solution' } else { 'not installed in target' }
        $lines.Add("Configured mode: $(ConvertTo-AnalysisMarkdownCell ([string]$solution.ConfiguredMode)). Target: $targetText. Status: **$solutionStatus**.")
        if (-not [string]::IsNullOrWhiteSpace([string]$solution.Reason)) {
            $lines.Add('')
            $lines.Add((ConvertTo-AnalysisMarkdownCell ([string]$solution.Reason)))
        }
        $items = @($solution.Items)
        if ($items.Count -eq 0) {
            if ($solution.Status -ne 'NotAssessed' -and $solution.Status -ne 'NotApplicable') {
                $lines.Add('')
                $lines.Add('No stale unmanaged components were identified.')
            }
            $lines.Add('')
            continue
        }
        $lines.Add('')
        $lines.Add('| Component type | Component | Table | Explicit membership | Remove action | Delete action | Blockers or reason |')
        $lines.Add('|---|---|---|---|---|---|---|')
        foreach ($item in $items) {
            $typeText = "$($item.ComponentType)"
            $nameText = if ([string]::IsNullOrWhiteSpace([string]$item.ComponentName)) { [string]$item.ObjectId } else { "$($item.ComponentName) [$($item.ObjectId)]" }
            $tableText = if ([string]::IsNullOrWhiteSpace([string]$item.DataverseTable)) { 'Not identified' } else { [string]$item.DataverseTable }
            $explicitText = if ($item.HasExplicitMembership) { 'Explicit' } else { 'Implied by table' }
            if ($item.Shared) { $explicitText += '; shared' }
            $deleteText = if ($null -ne $item.DeletePrimitive -and -not [string]::IsNullOrWhiteSpace([string]$item.DeletePrimitive)) { "$($item.DeleteAction) ($($item.DeletePrimitive))" } else { [string]$item.DeleteAction }
            $reasonText = [string]$item.Reason
            if ([string]::IsNullOrWhiteSpace($reasonText) -and $item.Unassessable) { $reasonText = 'Component type could not be assessed.' }
            if ([string]::IsNullOrWhiteSpace($reasonText)) { $reasonText = '-' }
            $lines.Add("| $(ConvertTo-AnalysisMarkdownCell $typeText) | $(ConvertTo-AnalysisMarkdownCell $nameText) | $(ConvertTo-AnalysisMarkdownCell $tableText) | $(ConvertTo-AnalysisMarkdownCell $explicitText) | $(ConvertTo-AnalysisMarkdownCell ([string]$item.RemoveAction)) | $(ConvertTo-AnalysisMarkdownCell $deleteText) | $(ConvertTo-AnalysisMarkdownCell $reasonText) |")
        }
        $lines.Add('')
    }
}
