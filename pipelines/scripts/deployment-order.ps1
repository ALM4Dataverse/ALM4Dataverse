<#
.SYNOPSIS
    Dependency-aware deployment ordering for configured items and hooks.
.DESCRIPTION
    Provides the optional dependsOn contract on configured deployment items and hooks,
    built-in phase anchors and wildcard collection references. Resolves every item to
    an ordered deployment phase while keeping the built-in safety spine fixed.
#>

$script:AlmDeploymentPhaseDefinitions = @(
    [pscustomobject]@{ Name = 'preDeploy'; Aliases = @('preDeploymentSettings', 'appsInstalled'); RunHook = $true; Label = 'After pre-deployment settings and the preDeploy hook' }
    [pscustomobject]@{ Name = 'preImport'; Aliases = @(); RunHook = $true; Label = 'Before solutions are staged' }
    [pscustomobject]@{ Name = 'postImport'; Aliases = @('solutionsStaged'); RunHook = $true; Label = 'After solutions are staged' }
    [pscustomobject]@{ Name = 'dataMigrations'; Aliases = @(); RunHook = $true; Label = 'Before managed solution upgrades' }
    [pscustomobject]@{ Name = 'afterUpgrade'; Aliases = @('solutionsUpgraded'); RunHook = $true; Label = 'After solution upgrades' }
    [pscustomobject]@{ Name = 'afterActivation'; Aliases = @('processesActivated'); RunHook = $true; Label = 'After process activation' }
    [pscustomobject]@{ Name = 'afterPublish'; Aliases = @('customizationsPublished'); RunHook = $true; Label = 'After customizations are published' }
    [pscustomobject]@{ Name = 'beforeData'; Aliases = @('contentUploaded'); RunHook = $true; Label = 'Before declarative data deployment' }
    [pscustomobject]@{ Name = 'afterData'; Aliases = @(); RunHook = $true; Label = 'After declarative data deployment' }
    [pscustomobject]@{ Name = 'afterSharePoint'; Aliases = @('sharePointDeployed'); RunHook = $true; Label = 'After SharePoint PnP provisioning' }
    [pscustomobject]@{ Name = 'afterCmrApps'; Aliases = @('cmrAppsDeployed'); RunHook = $false; Label = 'After CMR app deployment' }
    [pscustomobject]@{ Name = 'postDeploy'; Aliases = @(); RunHook = $true; Label = 'After the postDeploy hook' }
    [pscustomobject]@{ Name = 'postDeploySettings'; Aliases = @('postDeploymentSettings'); RunHook = $false; Label = 'After post-deployment settings' }
)

$script:AlmDeploymentKindDefinitions = [ordered]@{
    module      = [pscustomobject]@{ DefaultPhase = 'preDeploy'; MinimumPhase = 'preDeploy'; CategoryRank = 0 }
    data        = [pscustomobject]@{ DefaultPhase = 'beforeData'; MinimumPhase = 'preDeploy'; CategoryRank = 1 }
    sharepoint  = [pscustomobject]@{ DefaultPhase = 'afterData'; MinimumPhase = 'preDeploy'; CategoryRank = 2 }
    codeSite    = [pscustomobject]@{ DefaultPhase = 'afterPublish'; MinimumPhase = 'afterPublish'; CategoryRank = 3 }
    classicSite = [pscustomobject]@{ DefaultPhase = 'afterPublish'; MinimumPhase = 'afterPublish'; CategoryRank = 4 }
    cmrApp      = [pscustomobject]@{ DefaultPhase = 'afterSharePoint'; MinimumPhase = 'afterPublish'; CategoryRank = 5 }
}

$script:AlmHookStageOperations = [ordered]@{
    Build      = @('preBuild', 'postBuild')
    Export     = @('preExport', 'preExportSolution', 'parallelExportSolution', 'postExportSolution', 'postExport')
    Deployment = @(
        'preDeploy', 'preImport', 'preSolutionImport', 'postSolutionImport', 'postImport',
        'dataMigrations', 'postSolutionUpgrade', 'afterUpgrade', 'afterActivation',
        'afterPublish', 'beforeData', 'afterData', 'afterSharePoint', 'postDeploy'
    )
    Verification = @('postDeployVerification')
}

$script:AlmHookStageDeploymentPhases = @{
    preDeploy            = 'preDeploy'
    preImport            = 'preImport'
    preSolutionImport    = 'postImport'
    postSolutionImport   = 'postImport'
    postImport           = 'postImport'
    dataMigrations       = 'dataMigrations'
    postSolutionUpgrade  = 'afterUpgrade'
    afterUpgrade         = 'afterUpgrade'
    afterActivation      = 'afterActivation'
    afterPublish         = 'afterPublish'
    beforeData           = 'beforeData'
    afterData            = 'afterData'
    afterSharePoint      = 'afterSharePoint'
    postDeploy           = 'postDeploy'
}

function Get-AlmDeploymentPhaseOrder {
    <#
    .SYNOPSIS
        Returns the ordered deployment phases that can receive items or hooks.
    #>
    [CmdletBinding()]
    [OutputType([object[]])]
    param()
    return @($script:AlmDeploymentPhaseDefinitions | ForEach-Object {
            [pscustomobject]@{
                Name     = $_.Name
                Aliases  = @($_.Aliases)
                RunHook  = [bool]$_.RunHook
                Label    = $_.Label
            }
        })
}

function Get-AlmDeploymentPhase {
    <#
    .SYNOPSIS
        Resolves a canonical deployment phase name or documented alias.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param([Parameter(Mandatory)][AllowEmptyString()][string]$Name)

    $wanted = $Name.Trim()
    $index = 0
    foreach ($phase in $script:AlmDeploymentPhaseDefinitions) {
        if ($phase.Name -ieq $wanted -or @($phase.Aliases | Where-Object { $_ -ieq $wanted }).Count -gt 0) {
            return [pscustomobject]@{ Name = $phase.Name; Aliases = @($phase.Aliases); RunHook = [bool]$phase.RunHook; Label = $phase.Label; Rank = $index }
        }
        $index++
    }
    $supported = @($script:AlmDeploymentPhaseDefinitions | ForEach-Object { $_.Name })
    throw "Unknown deployment phase '$Name'. Supported phases: $($supported -join ', ')."
}

function Get-AlmDeploymentPhaseRank {
    <#
    .SYNOPSIS
        Returns the zero-based rank of a deployment phase.
    #>
    [CmdletBinding()]
    [OutputType([int])]
    param([Parameter(Mandatory)][string]$Phase)
    return (Get-AlmDeploymentPhase -Name $Phase).Rank
}

function Get-AlmDeploymentHookPhase {
    <#
    .SYNOPSIS
        Maps a deployment hook stage to the deployment phase where its items run.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][string]$Stage)
    foreach ($key in $script:AlmHookStageDeploymentPhases.Keys) {
        if ($key -ieq $Stage) { return [string]$script:AlmHookStageDeploymentPhases[$key] }
    }
    throw "Hook stage '$Stage' is not part of Deployment."
}

function Test-AlmDeploymentPerSolutionHookStage {
    <#
    .SYNOPSIS
        Returns whether a deployment hook stage runs once for each solution.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param([Parameter(Mandatory)][string]$Stage)
    return $Stage -in @('preSolutionImport', 'postSolutionImport', 'postSolutionUpgrade')
}

function Get-AlmDeploymentHookPrerequisiteRankLimit {
    <#
    .SYNOPSIS
        Returns the latest phase milestone completed before a hook stage begins.
    .DESCRIPTION
        Per-solution hooks run inside solution staging or upgrade loops, so milestones
        for the enclosing phase are not complete when their first invocation runs.
    #>
    [CmdletBinding()]
    [OutputType([int])]
    param([Parameter(Mandatory)][string]$Stage)
    $phaseName = Get-AlmDeploymentHookPhase -Stage $Stage
    $phaseRank = (Get-AlmDeploymentPhase -Name $phaseName).Rank
    if (Test-AlmDeploymentPerSolutionHookStage -Stage $Stage) { return [int]$phaseRank - 1 }
    return [int]$phaseRank
}

function Get-AlmDeploymentKindDefinition {
    <#
    .SYNOPSIS
        Returns default and minimum phase metadata for one configurable item kind.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param([Parameter(Mandatory)][string]$Kind)
    foreach ($key in $script:AlmDeploymentKindDefinitions.Keys) {
        if ($key -ieq $Kind) { return $script:AlmDeploymentKindDefinitions[$key] }
    }
    throw "Unknown deployment item kind '$Kind'."
}

function ConvertTo-AlmDeploymentStepReference {
    <#
    .SYNOPSIS
        Normalizes the spelling of an item, hook, phase or solution reference.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][string]$Reference)

    $trimmed = $Reference.Trim()
    if ($trimmed -match '^(?i)(module|codeSite):(.*)$') {
        return "$($Matches[1].ToLowerInvariant()):$(($Matches[2].Trim().Replace('\', '/')).TrimEnd('/'))"
    }
    if ($trimmed -match '^(?i)(data|sharepoint|classicSite|cmrApp|hook|solution|phase):(.*)$') {
        return "$($Matches[1].ToLowerInvariant()):$($Matches[2].Trim())"
    }
    return $trimmed
}

function Get-AlmDeploymentDependencyList {
    <#
    .SYNOPSIS
        Reads and validates a dependsOn value from a configured item.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter()][AllowNull()][object]$Entry,
        [Parameter(Mandatory)][string]$Label
    )

    if ($null -eq $Entry -or $Entry -isnot [System.Collections.IDictionary] -or -not $Entry.Contains('dependsOn') -or $null -eq $Entry['dependsOn']) {
        return [pscustomobject]@{ Provided = $false; References = @() }
    }
    $raw = $Entry['dependsOn']
    if ($raw -is [string]) { $raw = @($raw) }
    elseif ($raw -is [System.Collections.IDictionary] -or $raw -isnot [System.Collections.IEnumerable]) {
        throw "$Label dependsOn must be a string or an array of strings."
    }
    $references = [System.Collections.Generic.List[string]]::new()
    foreach ($value in @($raw)) {
        if ($value -isnot [string] -or [string]::IsNullOrWhiteSpace($value)) {
            throw "$Label dependsOn entries must be non-empty strings."
        }
        $normalized = ConvertTo-AlmDeploymentStepReference -Reference $value
        if (-not $references.Contains($normalized)) { $references.Add($normalized) }
    }
    return [pscustomobject]@{ Provided = $true; References = @($references.ToArray()) }
}

function Get-AlmDeploymentPlanItem {
    <#
    .SYNOPSIS
        Creates an internal planner node for one configured deployment item.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][string]$Id,
        [Parameter(Mandatory)][string]$Kind,
        [Parameter(Mandatory)][string]$Label,
        [Parameter()][string[]]$DependsOn = @(),
        [Parameter()][bool]$HasExplicitDependencies = $false,
        [Parameter()][int]$OrderIndex = 0,
        [Parameter()][AllowNull()][object]$Entry = $null,
        [Parameter()][AllowNull()][object]$Metadata = $null
    )

    $definition = Get-AlmDeploymentKindDefinition -Kind $Kind
    $defaultPhase = Get-AlmDeploymentPhase -Name $definition.DefaultPhase
    $minimumPhase = Get-AlmDeploymentPhase -Name $definition.MinimumPhase
    return [pscustomobject]@{
        Id                      = $Id
        Kind                    = $Kind
        IsHook                  = $false
        Label                   = $Label
        DependsOn               = @($DependsOn)
        HasExplicitDependencies = $HasExplicitDependencies
        DefaultPhase            = $defaultPhase.Name
        DefaultRank             = $defaultPhase.Rank
        MinimumRank             = $minimumPhase.Rank
        CategoryRank            = [int]$definition.CategoryRank
        OrderIndex              = $OrderIndex
        Entry                   = $Entry
        Metadata                = $Metadata
        Stage                   = ''
        Operation               = 'Deployment'
        ResolvedDependencies    = @()
        Slot                    = ''
        SlotRank                = -1
        ResolvedDependsOn       = @()
    }
}

function New-AlmDeploymentPlanItemCollection {
    <#
    .SYNOPSIS
        Collects configured deployment items from config.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Returns in-memory plan descriptors; it does not change system state.')]
    [CmdletBinding()]
    [OutputType([object[]])]
    param([Parameter(Mandatory)][System.Collections.IDictionary]$Config)

    $items = [System.Collections.Generic.List[object]]::new()
    $dataEntries = @()
    if ($Config.Contains('data') -and $null -ne $Config['data']) {
        $dataEntries = @(Get-AlmDataEntry -Config $Config)
    }
    $orderIndex = 0
    foreach ($entry in $dataEntries) {
        $explicit = [bool]$entry.DependsOnProvided
        if ($explicit) {
            $deps = Get-AlmDeploymentDependencyList -Entry @{ dependsOn = $entry.DependsOn } -Label "Configuration data job '$($entry.Name)'"
            $references = @($deps.References)
        }
        else {
            # The default serial chain is represented as implicit dependencies.
            $references = @($entry.DependsOn | ForEach-Object { ConvertTo-AlmDeploymentStepReference -Reference ([string]$_) })
        }
        $items.Add((Get-AlmDeploymentPlanItem -Id "data:$($entry.Name)" -Kind 'data' -Label "Configuration data: $($entry.Name)" `
                    -DependsOn @($references) -HasExplicitDependencies $explicit -OrderIndex $orderIndex -Entry $entry -Metadata $entry))
        $orderIndex++
    }
    if ($Config.Contains('modules') -and $null -ne $Config['modules'] -and $Config['modules'] -isnot [System.Collections.IDictionary] -and $Config['modules'] -isnot [string]) {
        foreach ($module in @($Config['modules'])) {
            if ($module -isnot [System.Collections.IDictionary]) { continue }
            $path = [string]$module['path']
            if ([string]::IsNullOrWhiteSpace($path)) { continue }
            $id = ConvertTo-AlmDeploymentStepReference -Reference "module:$path"
            $deps = Get-AlmDeploymentDependencyList -Entry $module -Label "Module '$path'"
            $items.Add((Get-AlmDeploymentPlanItem -Id $id -Kind 'module' -Label "Infrastructure module: $path" `
                        -DependsOn @($deps.References) -HasExplicitDependencies ([bool]$deps.Provided) -OrderIndex $orderIndex -Entry $module))
            $orderIndex++
        }
    }
    if ($Config.Contains('sharepointpnp') -and $Config['sharepointpnp'] -is [System.Collections.IDictionary] -and
        $Config['sharepointpnp'].Contains('sets') -and $null -ne $Config['sharepointpnp']['sets']) {
        foreach ($set in @($Config['sharepointpnp']['sets'])) {
            if ($set -isnot [System.Collections.IDictionary]) { continue }
            $name = ([string]$set['name']).Trim()
            if ([string]::IsNullOrWhiteSpace($name)) { continue }
            $deps = Get-AlmDeploymentDependencyList -Entry $set -Label "SharePoint PnP set '$name'"
            $items.Add((Get-AlmDeploymentPlanItem -Id "sharepoint:$name" -Kind 'sharepoint' -Label "SharePoint PnP templates: $name" `
                        -DependsOn @($deps.References) -HasExplicitDependencies ([bool]$deps.Provided) -OrderIndex $orderIndex -Entry $set))
            $orderIndex++
        }
    }
    if ($Config.Contains('classicPowerPagesSites') -and $null -ne $Config['classicPowerPagesSites'] -and $Config['classicPowerPagesSites'] -is [System.Collections.IEnumerable] -and $Config['classicPowerPagesSites'] -isnot [System.Collections.IDictionary] -and $Config['classicPowerPagesSites'] -isnot [string]) {
        foreach ($site in @($Config['classicPowerPagesSites'])) {
            if ($site -isnot [System.Collections.IDictionary]) { continue }
            $name = ([string]$site['name']).Trim()
            if ([string]::IsNullOrWhiteSpace($name)) { continue }
            $deps = Get-AlmDeploymentDependencyList -Entry $site -Label "Classic Power Pages site '$name'"
            $items.Add((Get-AlmDeploymentPlanItem -Id "classicSite:$name" -Kind 'classicSite' -Label "Classic Power Pages site: $name" `
                        -DependsOn @($deps.References) -HasExplicitDependencies ([bool]$deps.Provided) -OrderIndex $orderIndex -Entry $site))
            $orderIndex++
        }
    }
    $seenCodeSitePaths = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    if ($Config.Contains('solutions') -and $null -ne $Config['solutions'] -and $Config['solutions'] -is [System.Collections.IEnumerable] -and $Config['solutions'] -isnot [System.Collections.IDictionary] -and $Config['solutions'] -isnot [string]) {
        foreach ($solution in @($Config['solutions'])) {
            if ($solution -isnot [System.Collections.IDictionary]) { continue }
            $solutionName = [string]$solution['name']
            if ([string]::IsNullOrWhiteSpace($solutionName)) { continue }
            $solutionCodeSites = $solution['codeSites']
            if ($solutionCodeSites -is [string]) { $solutionCodeSites = @($solutionCodeSites) }
            foreach ($codeSite in @($solutionCodeSites)) {
                if ($null -eq $codeSite) { continue }
                $codeSitePath = if ($codeSite -is [string]) { $codeSite } elseif ($codeSite -is [System.Collections.IDictionary]) { [string]$codeSite['path'] } else { '' }
                if ([string]::IsNullOrWhiteSpace($codeSitePath)) { continue }
                $normalizedPath = $codeSitePath.Trim().Replace('\', '/').TrimEnd('/')
                if (-not $seenCodeSitePaths.Add($normalizedPath)) { continue }
                $entry = if ($codeSite -is [System.Collections.IDictionary]) { $codeSite } else { [ordered]@{ path = $normalizedPath } }
                $deps = Get-AlmDeploymentDependencyList -Entry $entry -Label "Code site '$normalizedPath'"
                $items.Add((Get-AlmDeploymentPlanItem -Id "codeSite:$normalizedPath" -Kind 'codeSite' -Label "Power Pages code site: $normalizedPath" `
                            -DependsOn @($deps.References) -HasExplicitDependencies ([bool]$deps.Provided) -OrderIndex $orderIndex -Entry $entry -Metadata ([pscustomobject]@{ SolutionName = $solutionName; Path = $normalizedPath })))
                $orderIndex++
            }
        }
    }
    if ($Config.Contains('cmrApps') -and $null -ne $Config['cmrApps']) {
        $configuredApps = $Config['cmrApps']
        if ($configuredApps -is [string]) { $configuredApps = @($configuredApps) }
        foreach ($app in @($configuredApps)) {
            $entry = if ($app -is [System.Collections.IDictionary]) { $app } else { [ordered]@{ key = [string]$app } }
            $appKey = ([string]$entry['key']).Trim()
            if ([string]::IsNullOrWhiteSpace($appKey)) { continue }
            $deps = Get-AlmDeploymentDependencyList -Entry $entry -Label "CMR app '$appKey'"
            $items.Add((Get-AlmDeploymentPlanItem -Id "cmrApp:$appKey" -Kind 'cmrApp' -Label "CMR app: $appKey" `
                        -DependsOn @($deps.References) -HasExplicitDependencies ([bool]$deps.Provided) -OrderIndex $orderIndex -Entry $entry -Metadata $appKey))
            $orderIndex++
        }
    }
    return @($items.ToArray())
}

function New-AlmDeploymentHookPlanItem {
    <#
    .SYNOPSIS
        Creates an internal planner node for one named hook entry.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Returns in-memory plan descriptors; it does not change system state.')]
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][pscustomobject]$Entry,
        [Parameter(Mandatory)][string]$Operation
    )

    $isDeployment = $Operation -eq 'Deployment'
    $slot = if ($isDeployment) { Get-AlmDeploymentHookPhase -Stage $Entry.Stage } else { '' }
    $slotRank = if ($isDeployment) { (Get-AlmDeploymentPhase -Name $slot).Rank } else { -1 }
    $id = if (-not [string]::IsNullOrWhiteSpace($Entry.Name)) { "hook:$($Entry.Name)" } else { "hook:unnamed:$($Entry.Stage):$($Entry.Index)" }
    return [pscustomobject]@{
        Id                      = $id
        Kind                    = 'hook'
        IsHook                  = $true
        Name                    = [string]$Entry.Name
        Script                  = [string]$Entry.Script
        Label                   = "Hook: $($Entry.Name) ($($Entry.Stage))"
        DependsOn               = @($Entry.DependsOn)
        HasExplicitDependencies = [bool]$Entry.HasExplicitDependencies
        DefaultPhase            = $slot
        DefaultRank             = $slotRank
        MinimumRank             = 0
        CategoryRank            = -1
        OrderIndex              = [int]$Entry.Index
        Entry                   = $Entry
        Metadata                = $Entry.Stage
        Stage                   = [string]$Entry.Stage
        Operation               = $Operation
        ResolvedDependencies    = @()
        Slot                    = $slot
        SlotRank                = $slotRank
        ResolvedDependsOn       = @()
        HookSlot                = $slot
        HookSlotRank            = $slotRank
    }
}

function Get-AlmDeploymentTargetIndex {
    <#
    .SYNOPSIS
        Builds the reference index for plan resolution and validation.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][AllowEmptyCollection()][object[]]$Items,
        [Parameter(Mandatory)][AllowEmptyCollection()][object[]]$Hooks
    )

    $itemById = [System.Collections.Generic.Dictionary[string, object]]::new([System.StringComparer]::OrdinalIgnoreCase)
    foreach ($item in @($Items)) {
        if ($itemById.ContainsKey($item.Id)) {
            throw "Deployment step identifier '$($item.Id)' is configured more than once."
        }
        $itemById[$item.Id] = $item
    }
    $hookById = [System.Collections.Generic.Dictionary[string, object]]::new([System.StringComparer]::OrdinalIgnoreCase)
    $hookByName = [System.Collections.Generic.Dictionary[string, object]]::new([System.StringComparer]::OrdinalIgnoreCase)
    foreach ($hook in @($Hooks)) {
        $hookById[$hook.Id] = $hook
        if (-not [string]::IsNullOrWhiteSpace($hook.Name)) {
            $hookByName[$hook.Name] = $hook
        }
    }
    return [pscustomobject]@{
        ItemById   = $itemById
        HookById   = $hookById
        HookByName = $hookByName
    }
}

function Get-AlmDeploymentReferenceKey {
    <#
    .SYNOPSIS
        Returns the normalized reference string for a dependency entry.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][string]$Reference)
    return ConvertTo-AlmDeploymentStepReference -Reference $Reference
}

function Resolve-AlmDeploymentReference {
    <#
    .SYNOPSIS
        Expands one configured dependency reference for plan resolution.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Returns all matching dependency targets for one configured reference.')]
    [CmdletBinding()]
    [OutputType([object[]])]
    param(
        [Parameter(Mandatory)][string]$Reference,
        [Parameter(Mandatory)][pscustomobject]$Index,
        [Parameter()][AllowNull()][object]$Source = $null,
        [Parameter()][AllowNull()][object[]]$Solutions = @()
    )

    $normalized = Get-AlmDeploymentReferenceKey -Reference $Reference
    if ($normalized -match '^(?i)phase:(.+)$') {
        $phase = Get-AlmDeploymentPhase -Name $Matches[1]
        return @([pscustomobject]@{ Kind = 'phase'; Slot = $phase.Name; SlotRank = $phase.Rank; Id = "phase:$($phase.Name)" })
    }
    if ($normalized -match '^(?i)solution:(.*)$') {
        $solutionName = $Matches[1].Trim()
        $solutionNames = @($Solutions | ForEach-Object { [string]$_ })
        if ($solutionName -eq '*') {
            if ($solutionNames.Count -eq 0) { throw "Dependency '$Reference' matches no configured solutions." }
            $phase = Get-AlmDeploymentPhase -Name 'postImport'
            return @([pscustomobject]@{ Kind = 'phase'; Slot = $phase.Name; SlotRank = $phase.Rank; Id = 'solution:*' })
        }
        if ($solutionNames.Count -eq 0 -or @($solutionNames | Where-Object { $_ -ieq $solutionName }).Count -eq 0) {
            throw "Dependency '$Reference' does not match a configured solution."
        }
        $phase = Get-AlmDeploymentPhase -Name 'postImport'
        return @([pscustomobject]@{ Kind = 'phase'; Slot = $phase.Name; SlotRank = $phase.Rank; Id = "solution:$solutionName" })
    }
    if ($normalized -match '^(?i)(module|data|sharepoint|codeSite|classicSite|cmrApp|hook):\*(.*)$') {
        $kind = $Matches[1].ToLowerInvariant()
        $suffix = $Matches[2]
        if ($suffix -ne '') { throw "Dependency '$Reference' is not a valid wildcard reference. Use '${kind}:*'." }
        if ($kind -eq 'hook') {
            $matchedNodes = @($Index.HookById.Values | Where-Object { $_.Operation -eq 'Deployment' })
        }
        else {
            $matchedNodes = @($Index.ItemById.Values | Where-Object { $_.Kind -eq $kind })
        }
        if ($Source -and $Source.Id -match "^(?i)${kind}:") {
            $matchedNodes = @($matchedNodes | Where-Object { $_.Id -ine $Source.Id })
        }
        if ($matchedNodes.Count -eq 0) { throw "Dependency '$Reference' matches no configured deployment steps." }
        return @($matchedNodes | Sort-Object OrderIndex | ForEach-Object {
                if ($_.IsHook) {
                    [pscustomobject]@{ Kind = 'node'; Id = $_.Id; Node = $_; Slot = $_.HookSlot; SlotRank = $_.HookSlotRank; IsHook = $true }
                }
                else {
                    [pscustomobject]@{ Kind = 'node'; Id = $_.Id; Node = $_; IsHook = $false }
                }
            })
    }
    if ($normalized -match '^(?i)hook:(.+)$') {
        $hookName = $Matches[1]
        if (-not $Index.HookByName.ContainsKey($hookName)) {
            throw "Hook dependency '$Reference' names unknown hook entry '$hookName'."
        }
        $hook = $Index.HookByName[$hookName]
        return @([pscustomobject]@{ Kind = 'node'; Id = $hook.Id; Node = $hook; IsHook = $true; Slot = $hook.HookSlot; SlotRank = $hook.HookSlotRank })
    }
    if ($normalized -match '^(?i)(module|data|sharepoint|codeSite|classicSite|cmrApp):(.+)$') {
        if (-not $Index.ItemById.ContainsKey($normalized)) {
            throw "Dependency '$Reference' names unknown deployment step '$normalized'."
        }
        $node = $Index.ItemById[$normalized]
        return @([pscustomobject]@{ Kind = 'node'; Id = $node.Id; Node = $node; IsHook = $false })
    }
    if ($normalized -notmatch ':') {
        # Bare names keep the historical data-entry and named-hook styles.
        if ($Source -and $Source.IsHook) {
            if (-not $Index.HookByName.ContainsKey($normalized)) {
                throw "Hook entry '$($Source.Name)' depends on unknown hook '$normalized'."
            }
            $hook = $Index.HookByName[$normalized]
            return @([pscustomobject]@{ Kind = 'node'; Id = $hook.Id; Node = $hook; IsHook = $true; Slot = $hook.HookSlot; SlotRank = $hook.HookSlotRank })
        }
        $dataId = "data:$normalized"
        if ($Index.ItemById.ContainsKey($dataId)) {
            $node = $Index.ItemById[$dataId]
            return @([pscustomobject]@{ Kind = 'node'; Id = $node.Id; Node = $node; IsHook = $false })
        }
        $hookId = "hook:$normalized"
        if ($Index.HookById.ContainsKey($hookId)) {
            $hook = $Index.HookById[$hookId]
            return @([pscustomobject]@{ Kind = 'node'; Id = $hook.Id; Node = $hook; IsHook = $true; Slot = $hook.HookSlot; SlotRank = $hook.HookSlotRank })
        }
    }
    throw "Dependency '$Reference' is not a recognized deployment step or phase."
}

function Test-AlmDeploymentHookStageDependency {
    <#
    .SYNOPSIS
        Validates hook-to-hook dependency operations and stage order.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][pscustomobject]$Source,
        [Parameter(Mandatory)][pscustomobject]$Target
    )
    if ($Source.Operation -ne $Target.Operation) {
        throw "Hook entry '$($Source.Name)' at stage '$($Source.Stage)' cannot depend on hook entry '$($Target.Name)' in a different operation family."
    }
    $sourceRank = Get-AlmHookStageRank -Stage $Source.Stage
    $targetRank = Get-AlmHookStageRank -Stage $Target.Stage
    if ($targetRank -gt $sourceRank) {
        throw "Hook entry '$($Source.Name)' at stage '$($Source.Stage)' cannot depend on later-stage hook entry '$($Target.Name)' at stage '$($Target.Stage)'."
    }
}

function Get-AlmDeploymentPlan {
    <#
    .SYNOPSIS
        Resolves configured items and hooks into an executable deployment plan.
    .DESCRIPTION
        Items keep their default phase unless they declare dependsOn, which replaces the
        default placement with dependencies on other configured steps, phase anchors,
        solution milestones or wildcard collections. Named hook entries retain their
        configured stage and can add dependency ordering. Validation rejects unknown
        references, cross-operation hook dependencies, later-phase hook dependencies,
        unsafe minimum-phase moves and cycles before deployment side effects.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Returns the resolved deployment plan as one object.')]
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param([Parameter(Mandatory)][System.Collections.IDictionary]$Config)

    $items = @(New-AlmDeploymentPlanItemCollection -Config $Config)
    $normalizedHooks = Get-AlmNormalizedHookEntry -Config $Config
    Assert-AlmNonDeploymentHookDependencies -Config $Config -Normalized $normalizedHooks
    $hooks = [System.Collections.Generic.List[object]]::new()
    foreach ($hookEntry in @($normalizedHooks.Entries)) {
        $operation = Get-AlmHookStageOperation -Stage $hookEntry.Stage
        if (-not $operation) {
            # Unknown hook stages are preserved for diagnostics and never invoked.
            continue
        }
        $hooks.Add((New-AlmDeploymentHookPlanItem -Entry $hookEntry -Operation $operation))
    }
    $index = Get-AlmDeploymentTargetIndex -Items $items -Hooks @($hooks.ToArray())
    $solutionNames = @()
    if ($Config.Contains('solutions') -and $null -ne $Config['solutions']) {
        foreach ($solution in @($Config['solutions'])) {
            if ($solution -is [System.Collections.IDictionary] -and -not [string]::IsNullOrWhiteSpace([string]$solution['name'])) {
                $solutionNames += [string]$solution['name']
            }
        }
    }

    $planNodes = @($items) + @($hooks.ToArray())
    foreach ($node in $planNodes) {
        if ($node.IsHook -and $node.Operation -ne 'Deployment') { continue }
        $resolved = [System.Collections.Generic.List[object]]::new()
        foreach ($reference in @($node.DependsOn)) {
            foreach ($target in @(Resolve-AlmDeploymentReference -Reference $reference -Index $index -Source $node -Solutions $solutionNames)) {
                if ($target.Kind -eq 'node' -and $target.Id -ieq $node.Id) {
                    throw "Deployment step '$($node.Id)' must not depend on itself."
                }
                if ($target.Kind -eq 'node' -and $target.IsHook) {
                    if ($node.IsHook) { Test-AlmDeploymentHookStageDependency -Source $node -Target $target.Node }
                    elseif ($target.Node.Operation -ne 'Deployment') {
                        throw "Deployment step '$($node.Id)' cannot depend on hook '$($target.Node.Name)' in a different operation family."
                    }
                }
                $resolved.Add([pscustomobject]@{ Reference = $reference; Target = $target })
            }
        }
        $node.ResolvedDependencies = @($resolved.ToArray())
    }

    # DFS cycle check and phase resolution. Hooks keep their stage slot; their explicit
    # dependencies must already have completed before the hook runs.
    $state = @{}
    $slotMemo = @{}
    $resolveNode = $null
    $resolveNode = {
        param($node)
        if ($slotMemo.ContainsKey($node.Id)) { return $slotMemo[$node.Id] }
        if ($state.ContainsKey($node.Id) -and $state[$node.Id] -eq 'visiting') {
            throw "Deployment step dependencies contain a cycle involving '$($node.Id)'."
        }
        $state[$node.Id] = 'visiting'
        $requiredRanks = [System.Collections.Generic.List[int]]::new()
        $isExplicit = [bool]$node.HasExplicitDependencies
        if ($node.IsHook) {
            $requiredRanks.Add([int]$node.HookSlotRank)
        }
        elseif (-not $isExplicit -or @($node.ResolvedDependencies).Count -eq 0) {
            $requiredRanks.Add([int]$node.DefaultRank)
        }
        foreach ($resolvedItem in @($node.ResolvedDependencies)) {
            $target = $resolvedItem.Target
            if ($target.Kind -eq 'phase') {
                $targetRank = [int]$target.SlotRank
                if ($node.IsHook) {
                    $rankLimit = Get-AlmDeploymentHookPrerequisiteRankLimit -Stage $node.Stage
                    if ($targetRank -gt $rankLimit) {
                        if (Test-AlmDeploymentPerSolutionHookStage -Stage $node.Stage) {
                            throw "Hook entry '$($node.Name)' at stage '$($node.Stage)' cannot depend on phase '$($target.Slot)' because per-solution hooks run before that milestone completes for every solution."
                        }
                        throw "Hook entry '$($node.Name)' at stage '$($node.Stage)' cannot depend on later phase '$($target.Slot)'."
                    }
                }
                else { $requiredRanks.Add($targetRank) }
                continue
            }
            $targetNode = $target.Node
            $targetRank = & $resolveNode $targetNode
            if ($node.IsHook) {
                if ($targetNode.IsHook) {
                    Test-AlmDeploymentHookStageDependency -Source $node -Target $targetNode
                }
                else {
                    if ($targetRank -ge $node.HookSlotRank) {
                        throw "Hook entry '$($node.Name)' at stage '$($node.Stage)' cannot depend on deployment step '$($targetNode.Id)' because hooks run before items in the same or later phase."
                    }
                }
                continue
            }
            $requiredRanks.Add($targetRank)
        }
        $state[$node.Id] = 'done'
        if ($node.IsHook) {
            $finalRank = [int]$node.HookSlotRank
        }
        else {
            $finalRank = ($requiredRanks | Measure-Object -Maximum).Maximum
            if ($finalRank -lt $node.MinimumRank) {
                $minimumName = @($script:AlmDeploymentPhaseDefinitions)[$node.MinimumRank].Name
                $slotName = @($script:AlmDeploymentPhaseDefinitions)[$finalRank].Name
                throw "Deployment step '$($node.Id)' cannot run in phase '$slotName'; its earliest allowed phase is '$minimumName'."
            }
            $node.SlotRank = [int]$finalRank
            $node.Slot = @($script:AlmDeploymentPhaseDefinitions)[$finalRank].Name
        }
        $slotMemo[$node.Id] = if ($node.IsHook) { [int]$node.HookSlotRank } else { [int]$node.SlotRank }
        return $slotMemo[$node.Id]
    }
    foreach ($node in $planNodes) {
        if ($node.IsHook -and ($node.Operation -ne 'Deployment' -or -not $node.HookSlot)) { continue }
        $null = & $resolveNode $node
    }
    # Build explicit dependency ID sets for each node after slot resolution.
    foreach ($node in $items) {
        $ids = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
        foreach ($resolvedItem in @($node.ResolvedDependencies)) {
            if ($resolvedItem.Target.Kind -eq 'node') { $null = $ids.Add($resolvedItem.Target.Node.Id) }
        }
        $node.ResolvedDependsOn = @($ids)
    }

    $itemsByPhase = [ordered]@{}
    foreach ($phase in $script:AlmDeploymentPhaseDefinitions) { $itemsByPhase[$phase.Name] = @() }
    foreach ($rank in 0..($script:AlmDeploymentPhaseDefinitions.Count - 1)) {
        $phaseName = $script:AlmDeploymentPhaseDefinitions[$rank].Name
        $phaseItems = @($items | Where-Object { $_.SlotRank -eq $rank } | Sort-Object CategoryRank, OrderIndex)
        $remaining = [System.Collections.Generic.List[object]]::new()
        foreach ($entry in $phaseItems) { $remaining.Add($entry) }
        $ordered = [System.Collections.Generic.List[object]]::new()
        $done = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
        while ($remaining.Count -gt 0) {
            $picked = $null
            foreach ($candidate in @($remaining)) {
                $pending = @($candidate.ResolvedDependsOn | Where-Object {
                        $depId = [string]$_
                        $depNode = $index.ItemById[$depId]
                        $null -ne $depNode -and $depNode.SlotRank -eq $candidate.SlotRank -and -not $done.Contains($depId)
                    })
                if ($pending.Count -eq 0) { $picked = $candidate; break }
            }
            if ($null -eq $picked) {
                throw "Deployment step dependencies contain an unresolved same-phase cycle in phase '$phaseName'."
            }
            $ordered.Add($picked)
            $null = $done.Add($picked.Id)
            [void]$remaining.Remove($picked)
        }
        $itemsByPhase[$phaseName] = @($ordered.ToArray())
    }

    $allById = [System.Collections.Generic.Dictionary[string, object]]::new([System.StringComparer]::OrdinalIgnoreCase)
    foreach ($key in $index.ItemById.Keys) { $allById[$key] = $index.ItemById[$key] }
    foreach ($hook in @($hooks | Where-Object { $_.Operation -eq 'Deployment' })) { $allById[$hook.Id] = $hook }
    foreach ($stage in @($normalizedHooks.ByStage.Keys)) {
        if ((Get-AlmHookStageOperation -Stage ([string]$stage)) -eq 'Deployment') {
            $null = @(Get-AlmHookStageEntryOrder -Config $Config -HookType ([string]$stage))
        }
    }
    return [pscustomobject]@{
        Phases       = @(Get-AlmDeploymentPhaseOrder)
        Items        = @($items)
        Hooks        = @($hooks | Where-Object { $_.Operation -eq 'Deployment' })
        ItemsByPhase = $itemsByPhase
        ItemById     = $allById
        Solutions    = @($solutionNames)
    }
}

function Assert-AlmDeploymentPlan {
    <#
    .SYNOPSIS
        Validates the resolved deployment plan before deployment side effects.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param([Parameter(Mandatory)][System.Collections.IDictionary]$Config)
    return (Get-AlmDeploymentPlan -Config $Config)
}

function Get-AlmHookStageOperation {
    <#
    .SYNOPSIS
        Returns the operation family that runs a hook stage.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][string]$Stage)
    foreach ($operation in $script:AlmHookStageOperations.Keys) {
        if ($Stage -in $script:AlmHookStageOperations[$operation]) { return [string]$operation }
    }
    return ''
}

function Get-AlmHookStageOrder {
    <#
    .SYNOPSIS
        Returns the ordered hook stage names for one operation family.
    #>
    [CmdletBinding()]
    [OutputType([string[]])]
    param([Parameter(Mandatory)][string]$Operation)
    if (-not $script:AlmHookStageOperations.Contains($Operation)) {
        throw "Unknown hook operation '$Operation'. Supported operations: $($script:AlmHookStageOperations.Keys -join ', ')."
    }
    return [string[]]$script:AlmHookStageOperations[$Operation]
}

function Get-AlmHookStageRank {
    <#
    .SYNOPSIS
        Returns the zero-based rank of a hook stage within its operation family.
    #>
    [CmdletBinding()]
    [OutputType([int])]
    param([Parameter(Mandatory)][string]$Stage)
    foreach ($operation in $script:AlmHookStageOperations.Keys) {
        $orderedStages = @($script:AlmHookStageOperations[$operation])
        for ($index = 0; $index -lt $orderedStages.Count; $index++) {
            if ($orderedStages[$index] -ieq $Stage) { return $index }
        }
    }
    throw "Unknown hook stage '$Stage'."
}

function Get-AlmNormalizedHookEntry {
    <#
    .SYNOPSIS
        Validates hook entry shapes and returns normalized string and named entries.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Returns the normalized hook configuration collection as one object.')]
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param([Parameter(Mandatory)][System.Collections.IDictionary]$Config)

    $entriesByStage = [ordered]@{}
    $allEntries = [System.Collections.Generic.List[object]]::new()
    $entriesByName = [System.Collections.Generic.Dictionary[string, object]]::new([System.StringComparer]::OrdinalIgnoreCase)
    if (-not $Config.Contains('hooks') -or $null -eq $Config['hooks']) {
        return [pscustomobject]@{ ByStage = $entriesByStage; ByName = $entriesByName; Entries = @() }
    }
    $hooks = $Config['hooks']
    if ($hooks -isnot [System.Collections.IDictionary]) {
        throw 'hooks must be a hashtable of stage names to script lists.'
    }
    $allowedEntryKeys = @('name', 'script', 'dependsOn', 'skipWhenDataverseDisabled')
    $legacyEntryKeys = @('path', 'skipWhenDataverseDisabled')
    foreach ($stageKey in $hooks.Keys) {
        $stage = [string]$stageKey
        # Unknown hook stages are reported by diagnostics and kept unchanged; the
        # runtime never invokes or validates their entries.
        if (-not (Get-AlmHookStageOperation -Stage $stage)) { continue }
        $rawValue = $hooks[$stageKey]
        $rawEntries = @()
        if ($null -ne $rawValue) {
            if ($rawValue -is [string] -or $rawValue -is [System.Collections.IDictionary]) { $rawEntries = @($rawValue) }
            elseif ($rawValue -is [System.Collections.IEnumerable]) { $rawEntries = @($rawValue) }
            else { throw "hooks.$stage must be a script path or an array of script paths and hashtable entries." }
        }
        $stageEntries = [System.Collections.Generic.List[object]]::new()
        $entryIndex = 0
        foreach ($rawEntry in $rawEntries) {
            $entryIndex++
            if ($null -eq $rawEntry) { continue }
            if ($rawEntry -is [string]) {
                if ([string]::IsNullOrWhiteSpace($rawEntry)) {
                    continue
                }
                $scriptPath = $rawEntry.Trim()
                $entry = [pscustomobject]@{
                    Stage                     = $stage
                    Index                     = $entryIndex
                    Name                      = ''
                    Script                    = $scriptPath
                    Path                      = $scriptPath
                    DependsOn                 = @()
                    HasExplicitDependencies   = $false
                    SkipWhenDataverseDisabled = $false
                }
            }
            elseif ($rawEntry -is [System.Collections.IDictionary]) {
                $isNamed = $rawEntry.Contains('name') -or $rawEntry.Contains('script') -or $rawEntry.Contains('dependsOn')
                if (-not $isNamed) {
                    $unknownKeys = @($rawEntry.Keys | Where-Object { [string]$_ -notin $legacyEntryKeys })
                    if ($unknownKeys.Count -gt 0) {
                        throw "Hooks.$stage entry has unsupported properties: $($unknownKeys -join ', '). Supported properties: path, skipWhenDataverseDisabled, name, script, dependsOn."
                    }
                    if (-not $rawEntry.Contains('path') -or $rawEntry['path'] -isnot [string] -or [string]::IsNullOrWhiteSpace($rawEntry['path'])) {
                        throw "Hooks.$stage entry must specify a non-empty path."
                    }
                    $skipWhenDataverseDisabled = $false
                    if ($rawEntry.Contains('skipWhenDataverseDisabled') -and $null -ne $rawEntry['skipWhenDataverseDisabled']) {
                        if ($rawEntry['skipWhenDataverseDisabled'] -isnot [bool]) {
                            throw "Hooks.$stage entry skipWhenDataverseDisabled must be `$true or `$false."
                        }
                        $skipWhenDataverseDisabled = [bool]$rawEntry['skipWhenDataverseDisabled']
                    }
                    $scriptPath = ([string]$rawEntry['path']).Trim()
                    $entry = [pscustomobject]@{
                        Stage                     = $stage
                        Index                     = $entryIndex
                        Name                      = ''
                        Script                    = $scriptPath
                        Path                      = $scriptPath
                        DependsOn                 = @()
                        HasExplicitDependencies   = $false
                        SkipWhenDataverseDisabled = $skipWhenDataverseDisabled
                    }
                }
                else {
                    $unknownKeys = @($rawEntry.Keys | Where-Object { [string]$_ -notin $allowedEntryKeys })
                    if ($unknownKeys.Count -gt 0) {
                        throw "hooks.$stage entry $entryIndex has unknown properties: $($unknownKeys -join ', '). Supported properties: $($allowedEntryKeys -join ', ')."
                    }
                    $name = [string]$rawEntry['name']
                    if ([string]::IsNullOrWhiteSpace($name) -or $name -notmatch '^[A-Za-z0-9][A-Za-z0-9_.-]*$') {
                        throw "hooks.$stage entry $entryIndex name must start with a letter or digit and contain only letters, digits, '_', '.' and '-'."
                    }
                    if ($entriesByName.ContainsKey($name)) {
                        throw "Hook entry name '$name' is used more than once."
                    }
                    $scriptPath = [string]$rawEntry['script']
                    if ([string]::IsNullOrWhiteSpace($scriptPath)) {
                        throw "Hook entry '$name' at stage '$stage' must define a non-empty script path."
                    }
                    $dependencies = @()
                    $hasExplicitDependencies = $false
                    if ($rawEntry.Contains('dependsOn') -and $null -ne $rawEntry['dependsOn']) {
                        $hasExplicitDependencies = $true
                        $rawDependencies = $rawEntry['dependsOn']
                        if ($rawDependencies -is [string]) { $rawDependencies = @($rawDependencies) }
                        elseif ($rawDependencies -is [System.Collections.IDictionary] -or $rawDependencies -isnot [System.Collections.IEnumerable]) {
                            throw "Hook entry '$name' dependsOn must be a string or an array of strings."
                        }
                        foreach ($dependency in @($rawDependencies)) {
                            if ($dependency -isnot [string] -or [string]::IsNullOrWhiteSpace($dependency)) {
                                throw "Hook entry '$name' dependsOn entries must not be empty."
                            }
                            $dependencies += (ConvertTo-AlmDeploymentStepReference -Reference $dependency)
                        }
                    }
                    $skipWhenDataverseDisabled = $false
                    if ($rawEntry.Contains('skipWhenDataverseDisabled') -and $null -ne $rawEntry['skipWhenDataverseDisabled']) {
                        if ($rawEntry['skipWhenDataverseDisabled'] -isnot [bool]) {
                            throw "Hooks.$stage entry skipWhenDataverseDisabled must be `$true or `$false."
                        }
                        $skipWhenDataverseDisabled = [bool]$rawEntry['skipWhenDataverseDisabled']
                    }
                    $entry = [pscustomobject]@{
                        Stage                     = $stage
                        Index                     = $entryIndex
                        Name                      = $name
                        Script                    = $scriptPath.Trim()
                        Path                      = $scriptPath.Trim()
                        DependsOn                 = @($dependencies | Select-Object -Unique)
                        HasExplicitDependencies   = $hasExplicitDependencies
                        SkipWhenDataverseDisabled = $skipWhenDataverseDisabled
                    }
                    $entriesByName[$name] = $entry
                }
            }
            else {
                throw "hooks.$stage entry $entryIndex must be a script path string or a hashtable with path, skipWhenDataverseDisabled, name, script and dependsOn."
            }
            $stageEntries.Add($entry)
            $allEntries.Add($entry)
        }
        $entriesByStage[$stage] = @($stageEntries.ToArray())
    }
    return [pscustomobject]@{
        ByStage = $entriesByStage
        ByName  = $entriesByName
        Entries = @($allEntries.ToArray())
    }
}

function Assert-AlmNonDeploymentHookDependencies {
    <#
    .SYNOPSIS
        Validates named hook dependencies for one non-deployment operation family.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Validates all configured hook dependencies for an operation family as one collection.')]
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][System.Collections.IDictionary]$Config,
        [Parameter(Mandatory)][pscustomobject]$Normalized,
        [Parameter()][string]$Operation = ''
    )

    $operationNames = @($script:AlmHookStageOperations.Keys | Where-Object {
            $_ -ne 'Deployment' -and ([string]::IsNullOrWhiteSpace($Operation) -or $_ -eq $Operation)
        })
    foreach ($operationName in $operationNames) {
        $named = @($Normalized.Entries | Where-Object {
                -not [string]::IsNullOrWhiteSpace($_.Name) -and (Get-AlmHookStageOperation -Stage $_.Stage) -eq $operationName
            })
        foreach ($entry in $named) {
            foreach ($dependency in @($entry.DependsOn)) {
                $normalizedDependency = ConvertTo-AlmDeploymentStepReference -Reference ([string]$dependency)
                $targetName = if ($normalizedDependency -match '^(?i)hook:(.+)$') {
                    $Matches[1]
                }
                elseif ($normalizedDependency -notmatch ':' -and $normalizedDependency -notmatch '\*') {
                    $normalizedDependency
                }
                else { '' }
                if ([string]::IsNullOrWhiteSpace($targetName) -or $targetName -eq '*') {
                    throw "Hook entry '$($entry.Name)' at stage '$($entry.Stage)' can only depend on named hooks in operation '$operationName'."
                }
                if ($targetName -ieq $entry.Name) {
                    throw "Hook entry '$($entry.Name)' must not depend on itself."
                }
                if (-not $Normalized.ByName.ContainsKey($targetName)) {
                    throw "Hook entry '$($entry.Name)' depends on unknown hook entry '$targetName'."
                }
                $target = $Normalized.ByName[$targetName]
                $targetOperation = Get-AlmHookStageOperation -Stage $target.Stage
                if ($targetOperation -ne $operationName) {
                    throw "Hook entry '$($entry.Name)' at stage '$($entry.Stage)' cannot depend on hook entry '$targetName' in a different operation family."
                }
                if ((Get-AlmHookStageRank -Stage $target.Stage) -gt (Get-AlmHookStageRank -Stage $entry.Stage)) {
                    throw "Hook entry '$($entry.Name)' at stage '$($entry.Stage)' cannot depend on later-stage hook entry '$targetName' at stage '$($target.Stage)'."
                }
            }
        }
        $remaining = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
        foreach ($entry in $named) { $null = $remaining.Add($entry.Name) }
        while ($remaining.Count -gt 0) {
            $progress = $false
            foreach ($name in @($remaining)) {
                $entry = $Normalized.ByName[$name]
                $unresolved = @($entry.DependsOn | ForEach-Object {
                        $normalizedDependency = ConvertTo-AlmDeploymentStepReference -Reference ([string]$_)
                        if ($normalizedDependency -match '^(?i)hook:(.+)$') { $Matches[1] } elseif ($normalizedDependency -notmatch ':' -and $normalizedDependency -notmatch '\*') { $normalizedDependency } else { $null }
                    } | Where-Object { $_ -and $remaining.Contains($_) })
                if ($unresolved.Count -eq 0) { $null = $remaining.Remove($name); $progress = $true }
            }
            if (-not $progress) {
                throw "Hook entry dependencies contain a cycle involving: $((@($remaining) | Sort-Object) -join ', ')."
            }
        }
    }
    foreach ($stage in @($Normalized.ByStage.Keys)) {
        $stageOperation = Get-AlmHookStageOperation -Stage ([string]$stage)
        if ($stageOperation -in $operationNames) {
            $null = @(Get-AlmHookStageEntryOrder -Config $Config -HookType ([string]$stage))
        }
    }
}

function Assert-AlmHookConfiguration {
    <#
    .SYNOPSIS
        Validates hook dependencies for one operation family or all operations.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][System.Collections.IDictionary]$Config,
        [Parameter()][string]$Operation = ''
    )

    if ([string]::IsNullOrWhiteSpace($Operation) -or $Operation -ieq 'Deployment') {
        $null = Get-AlmDeploymentPlan -Config $Config
        if ([string]::IsNullOrWhiteSpace($Operation) -or $Operation -ieq 'Deployment') { return }
    }
    $normalized = Get-AlmNormalizedHookEntry -Config $Config
    Assert-AlmNonDeploymentHookDependencies -Config $Config -Normalized $normalized -Operation $Operation
}

function Get-AlmHookStageEntryOrder {
    <#
    .SYNOPSIS
        Returns one hook stage's entries in dependency-respecting execution order.
    #>
    [CmdletBinding()]
    [OutputType([object[]])]
    param(
        [Parameter(Mandatory)][System.Collections.IDictionary]$Config,
        [Parameter(Mandatory)][string]$HookType
    )

    $normalized = Get-AlmNormalizedHookEntry -Config $Config
    if (-not $normalized.ByStage.Contains($HookType)) { return @() }
    $stageEntries = @($normalized.ByStage[$HookType])
    if ($stageEntries.Count -eq 0) { return @() }
    $namedInStage = [System.Collections.Generic.Dictionary[string, object]]::new([System.StringComparer]::OrdinalIgnoreCase)
    foreach ($entry in $stageEntries) {
        if (-not [string]::IsNullOrWhiteSpace($entry.Name)) { $namedInStage[$entry.Name] = $entry }
    }
    $prerequisites = [System.Collections.Generic.Dictionary[int, object[]]]::new()
    $previousIndex = $null
    foreach ($entry in $stageEntries) {
        $dependencies = [System.Collections.Generic.List[int]]::new()
        if ($entry.HasExplicitDependencies) {
            $entryOperation = Get-AlmHookStageOperation -Stage $entry.Stage
            foreach ($dependencyName in @($entry.DependsOn)) {
                $normalizedDependency = ConvertTo-AlmDeploymentStepReference -Reference ([string]$dependencyName)
                if ($normalizedDependency -match '^(?i)hook:\*$') {
                    if ($entryOperation -ne 'Deployment') {
                        throw "Hook entry '$($entry.Name)' at stage '$($entry.Stage)' can only depend on named hooks in operation '$entryOperation'."
                    }
                    foreach ($candidate in @($normalized.Entries)) {
                        if ((Get-AlmHookStageOperation -Stage $candidate.Stage) -ne 'Deployment') { continue }
                        $candidateLabel = if (-not [string]::IsNullOrWhiteSpace($candidate.Name)) { $candidate.Name } else { $candidate.Script }
                        if ((Get-AlmHookStageRank -Stage $candidate.Stage) -gt (Get-AlmHookStageRank -Stage $entry.Stage)) {
                            throw "Hook entry '$($entry.Name)' at stage '$($entry.Stage)' cannot depend on later-stage hook entry '$candidateLabel' at stage '$($candidate.Stage)'."
                        }
                        if ($candidate.Stage -ieq $entry.Stage -and [int]$candidate.Index -ne [int]$entry.Index) {
                            if (-not $dependencies.Contains([int]$candidate.Index)) { $dependencies.Add([int]$candidate.Index) }
                        }
                    }
                    continue
                }
                $targetName = if ($normalizedDependency -match '^(?i)hook:(.+)$') {
                    $Matches[1]
                }
                elseif ($normalizedDependency -notmatch ':' -and $normalizedDependency -notmatch '\*') {
                    $normalizedDependency
                }
                else { '' }
                if (-not $targetName) { continue }
                if ($targetName -ieq $entry.Name) {
                    throw "Hook entry '$($entry.Name)' must not depend on itself."
                }
                if (-not $normalized.ByName.ContainsKey($targetName)) {
                    throw "Hook entry '$($entry.Name)' depends on unknown hook entry '$targetName'."
                }
                $targetEntry = $normalized.ByName[$targetName]
                if ((Get-AlmHookStageOperation -Stage $targetEntry.Stage) -ne $entryOperation) {
                    throw "Hook entry '$($entry.Name)' at stage '$($entry.Stage)' cannot depend on hook entry '$targetName' in a different operation family."
                }
                if ((Get-AlmHookStageRank -Stage $targetEntry.Stage) -gt (Get-AlmHookStageRank -Stage $entry.Stage)) {
                    throw "Hook entry '$($entry.Name)' at stage '$($entry.Stage)' cannot depend on later-stage hook entry '$targetName' at stage '$($targetEntry.Stage)'."
                }
                if ($namedInStage.ContainsKey($targetName)) {
                    $dependencyIndex = [int]$namedInStage[$targetName].Index
                    if ($dependencyIndex -ne [int]$entry.Index -and -not $dependencies.Contains($dependencyIndex)) { $dependencies.Add($dependencyIndex) }
                }
            }
        }
        elseif ($null -ne $previousIndex) {
            $dependencies.Add([int]$previousIndex)
        }
        $prerequisites[[int]$entry.Index] = @($dependencies.ToArray())
        $previousIndex = [int]$entry.Index
    }
    $ordered = [System.Collections.Generic.List[object]]::new()
    $emitted = [System.Collections.Generic.HashSet[int]]::new()
    while ($ordered.Count -lt $stageEntries.Count) {
        $progress = $false
        foreach ($entry in $stageEntries) {
            if ($emitted.Contains([int]$entry.Index)) { continue }
            $pending = @($prerequisites[[int]$entry.Index] | Where-Object { -not $emitted.Contains([int]$_) })
            if ($pending.Count -eq 0) {
                $ordered.Add($entry)
                $null = $emitted.Add([int]$entry.Index)
                $progress = $true
                break
            }
        }
        if (-not $progress) {
            $pendingNames = @($stageEntries | Where-Object { -not $emitted.Contains([int]$_.Index) } | ForEach-Object { if ($_.Name) { $_.Name } else { $_.Script } })
            throw "Hook stage '$HookType' entries have unresolved dependencies: $($pendingNames -join ', ')."
        }
    }
    return @($ordered.ToArray())
}

function Invoke-OptionalAlmDeploymentHook {
    <#
    .SYNOPSIS
        Invokes a configured hook stage only when entries are configured for it.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$HookType,
        [Parameter(Mandatory)][string]$BaseDirectory,
        [Parameter(Mandatory)][hashtable]$Config,
        [Parameter()][hashtable]$AdditionalContext = @{}
    )

    if (-not $Config.ContainsKey('hooks') -or $Config['hooks'] -isnot [System.Collections.IDictionary]) { return }
    if (-not $Config['hooks'].ContainsKey($HookType)) { return }
    $configuredHooks = $Config['hooks'][$HookType]
    if ($configuredHooks -is [string]) {
        if ([string]::IsNullOrWhiteSpace($configuredHooks)) { return }
    }
    elseif ($configuredHooks -is [System.Collections.IDictionary]) {
        # A single object entry is a configured hook stage.
    }
    elseif ($null -eq $configuredHooks -or @($configuredHooks).Count -eq 0) {
        return
    }
    Invoke-Hook -HookType $HookType -BaseDirectory $BaseDirectory -Config $Config -AdditionalContext $AdditionalContext
}

function Get-AlmDeploymentItemStage {
    <#
    .SYNOPSIS
        Compatibility helper returning the canonical default phase for an item.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'Config', Justification = 'Compatibility parameter retained for callers of the former item-stage helper.')]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'ItemId', Justification = 'Compatibility parameter retained for callers of the former item-stage helper.')]
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][System.Collections.IDictionary]$Config,
        [Parameter(Mandatory)][string]$ItemId,
        [Parameter(Mandatory)][string]$DefaultStage
    )
    return (Get-AlmDeploymentPhase -Name $DefaultStage).Name
}
