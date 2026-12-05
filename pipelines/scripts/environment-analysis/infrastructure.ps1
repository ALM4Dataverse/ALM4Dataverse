function ConvertFrom-AnalysisBicepWhatIf {
    [CmdletBinding()]
    [OutputType([object[]])]
    param([Parameter(Mandatory)][AllowEmptyCollection()][object[]]$Output)

    $json = @($Output | ForEach-Object { [string]$_ }) -join "`n"
    $result = ConvertFrom-Json -InputObject $json -AsHashtable -ErrorAction Stop
    if ($result -isnot [System.Collections.IDictionary] -or -not $result.Contains('changes')) {
        throw 'Azure What-If returned an unexpected result.'
    }

    foreach ($change in @($result['changes'])) {
        $changeType = [string]$change['changeType']
        if ($changeType -in @('NoChange', 'NoEffect')) { continue }
        $operation = switch ($changeType) {
            'Create' { 'Create' }
            'Modify' { 'Update' }
            'Delete' { 'Delete' }
            { $_ -in @('Deploy', 'Ignore') } { 'Unassessed' }
            'Unsupported' { 'Unassessed' }
            default { 'Unassessed' }
        }
        [pscustomobject]@{
            Operation = $operation
            Resource  = [string]$change['resourceId']
            Reason    = if ($operation -eq 'Unassessed') { 'Azure What-If could not fully assess this resource change.' } else { '' }
        }
    }
}

function ConvertFrom-AnalysisTerraformPlan {
    [CmdletBinding()]
    [OutputType([object[]])]
    param([Parameter(Mandatory)][AllowEmptyCollection()][object[]]$Output)

    foreach ($line in $Output) {
        if ([string]::IsNullOrWhiteSpace([string]$line)) { continue }
        try {
            $planEvent = ConvertFrom-Json -InputObject ([string]$line) -AsHashtable -ErrorAction Stop
        }
        catch {
            throw 'Terraform returned an unexpected plan event.'
        }
        if ([string]$planEvent['type'] -eq 'output_change') {
            [pscustomobject]@{
                Operation = 'Unassessed'
                Resource  = [string]$planEvent['change']['name']
                Reason    = 'Terraform reported an output change that is not a resource operation.'
            }
            continue
        }
        if ([string]$planEvent['type'] -ne 'planned_change') { continue }

        $change = $planEvent['change']
        $action = [string]$change['action']
        if ($action.ToLowerInvariant() -in @('no-op', 'noop', 'read')) { continue }
        $operation = switch ($action.ToLowerInvariant()) {
            { $_ -in @('create', 'update', 'delete') } { (Get-Culture).TextInfo.ToTitleCase($_) }
            { $_ -in @('replace', 'create,delete', 'delete,create', 'create-delete', 'delete-create') } { 'Replace' }
            default { 'Unassessed' }
        }
        [pscustomobject]@{
            Operation = $operation
            Resource  = [string]$change['resource']['addr']
            Reason    = if ($operation -eq 'Unassessed') { 'Terraform returned an action that the report does not yet classify.' } else { '' }
        }
    }
}

function Get-AnalysisInfrastructureImpact {
    <#
    .SYNOPSIS
        Produces a read-only plan for each configured infrastructure module.
    .DESCRIPTION
        The report keeps only resource identifiers, addresses, actions and safe
        assessment messages. Provider output and resolved parameter values stay
        in memory and are not written to the report.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][System.Collections.IDictionary]$Config,
        [Parameter(Mandatory)][string]$ArtifactsPath
    )

    $definitions = @()
    if ($Config.Contains('modules') -and $null -ne $Config['modules']) {
        $definitions = @($Config['modules'])
    }
    if ($definitions.Count -eq 0) {
        return [pscustomobject]@{
            Status          = 'NotConfigured'
            Modules         = @()
            Operations      = @()
            UnsupportedItems = @()
        }
    }

    $moduleReports = [System.Collections.Generic.List[object]]::new()
    $unsupportedItems = [System.Collections.Generic.List[object]]::new()
    $allOperations = [System.Collections.Generic.List[object]]::new()
    for ($index = 0; $index -lt $definitions.Count; $index++) {
        $definition = $definitions[$index]
        $moduleNumber = $index + 1
        $moduleName = if ($definition -is [System.Collections.IDictionary] -and -not [string]::IsNullOrWhiteSpace([string]$definition['name'])) {
            [string]$definition['name']
        }
        else {
            "Module $moduleNumber"
        }
        $moduleType = if ($definition -is [System.Collections.IDictionary]) { [string]$definition['type'] } else { '' }
        $moduleType = if ($moduleType) { $moduleType.ToUpperInvariant() } else { 'Unknown' }
        $status = 'Assessed'
        $reason = ''
        $operations = @()

        try {
            $resolvedModules = @(Get-AlmModuleConfiguration -Config @{ modules = @($definition) })
            if ($resolvedModules.Count -ne 1) { throw 'Module configuration could not be resolved.' }
            $plan = @(Invoke-AlmInfrastructureModule -BaseDirectory $ArtifactsPath -Modules $resolvedModules -PlanOnly)
            if ($plan.Count -ne 1) { throw 'Infrastructure planner returned an unexpected result.' }
            $operations = if ($moduleType -eq 'BICEP') {
                @(ConvertFrom-AnalysisBicepWhatIf -Output @($plan[0].Output))
            }
            elseif ($moduleType -eq 'TERRAFORM') {
                @(ConvertFrom-AnalysisTerraformPlan -Output @($plan[0].Output))
            }
            else {
                throw 'Unsupported infrastructure module type.'
            }
            if (@($operations | Where-Object Operation -eq 'Unassessed').Count -gt 0) {
                $status = 'PartiallyAssessed'
            }
        }
        catch {
            $status = 'Unassessed'
            $reason = 'A read-only infrastructure plan could not be completed. Check the module configuration, target scope, and pipeline permissions.'
            $operations = @([pscustomobject]@{
                    Operation = 'Unassessed'
                    Resource  = ''
                    Reason    = $reason
                })
        }

        $moduleReport = [pscustomobject]@{
            Name       = $moduleName
            Type       = $moduleType
            Status     = $status
            Operations = @($operations)
            Reason     = $reason
        }
        $moduleReports.Add($moduleReport)
        foreach ($operation in $operations) {
            $allOperations.Add([pscustomobject]@{
                    Module    = $moduleName
                    Type      = $moduleType
                    Operation = $operation.Operation
                    Resource  = $operation.Resource
                    Reason    = $operation.Reason
                })
        }
        if ($status -ne 'Assessed') {
            $unsupportedItems.Add([pscustomobject]@{
                    Type       = 'InfrastructureModule'
                    ConfigPath = "modules[$index]"
                    Name       = $moduleName
                    Status     = 'NotCompared'
                    Reason     = if ($reason) { $reason } else { 'The infrastructure plan includes an operation that could not be assessed.' }
                })
        }
    }

    [pscustomobject]@{
        Status           = if (@($moduleReports | Where-Object Status -ne 'Assessed').Count -gt 0) { 'PartiallyAssessed' } else { 'Assessed' }
        Modules          = @($moduleReports.ToArray())
        Operations       = @($allOperations.ToArray())
        UnsupportedItems = @($unsupportedItems.ToArray())
    }
}
