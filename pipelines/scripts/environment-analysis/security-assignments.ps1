function Get-AnalysisSecurityAssignmentImpact {
    <#
    .SYNOPSIS
        Builds the read-only security-assignment comparison for COMPARE.
    .DESCRIPTION
        Uses the same planner as DEPLOY and converts unassessed rules into the
        unsupported configured-item inventory. The plan itself is returned for the
        JSON report and Markdown section.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][System.Collections.IDictionary]$Config,
        [Parameter(Mandatory)][AllowNull()]$Connection,
        [Parameter(Mandatory)][string]$EnvironmentName
    )

    $plan = Get-AlmSecurityAssignmentPlan -Config $Config -Connection $Connection -EnvironmentName $EnvironmentName
    $unsupported = [System.Collections.Generic.List[object]]::new()
    foreach ($rule in @($plan.Rules | Where-Object { $_.Status -ne 'Assessed' })) {
        $collectionPath = switch ([string]$rule.Collection) {
            'securityRoles' { 'securityRoles' }
            'columnSecurityProfiles' { 'columnSecurityProfiles' }
            'teamMemberships' { 'teamMemberships' }
            default { [string]$rule.Collection }
        }
        $type = switch ([string]$rule.Type) {
            'SecurityRole' { 'SecurityRoleAssignment' }
            'ColumnSecurityProfile' { 'ColumnSecurityProfileAssignment' }
            'TeamMembership' { 'TeamMembershipAssignment' }
            default { 'SecurityAssignment' }
        }
        $unsupported.Add([pscustomobject]@{
                Type       = $type
                ConfigPath = "securityAssignments.$collectionPath[$($rule.CollectionIndex)]"
                Name       = "$($rule.Type) for $($rule.PrincipalType) '$($rule.PrincipalName)'"
                Status     = 'NotCompared'
                Reason     = [string]$rule.Reason
            })
    }

    return [pscustomobject]@{
        Plan             = $plan
        UnsupportedItems = @($unsupported.ToArray())
    }
}
