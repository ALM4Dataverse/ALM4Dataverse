function Get-SetupDeploymentPhaseOrder {
    <#
    .SYNOPSIS
        Returns the ordered deployment phases exposed by guided setup.
    #>
    [CmdletBinding()]
    [OutputType([object[]])]
    param()
    return @(
        [pscustomobject]@{ Name = 'preDeploy'; Aliases = @('preDeploymentSettings', 'appsInstalled'); Label = 'After pre-deployment settings and the preDeploy hook'; RunHook = $true }
        [pscustomobject]@{ Name = 'preImport'; Aliases = @(); Label = 'Before solutions are staged'; RunHook = $true }
        [pscustomobject]@{ Name = 'postImport'; Aliases = @('solutionsStaged'); Label = 'After solutions are staged'; RunHook = $true }
        [pscustomobject]@{ Name = 'dataMigrations'; Aliases = @(); Label = 'Before managed solution upgrades'; RunHook = $true }
        [pscustomobject]@{ Name = 'afterUpgrade'; Aliases = @('solutionsUpgraded'); Label = 'After solution upgrades'; RunHook = $true }
        [pscustomobject]@{ Name = 'afterActivation'; Aliases = @('processesActivated'); Label = 'After process activation'; RunHook = $true }
        [pscustomobject]@{ Name = 'afterPublish'; Aliases = @('customizationsPublished'); Label = 'After customizations are published'; RunHook = $true }
        [pscustomobject]@{ Name = 'beforeData'; Aliases = @('contentUploaded'); Label = 'Before declarative data deployment'; RunHook = $true }
        [pscustomobject]@{ Name = 'afterData'; Aliases = @(); Label = 'After declarative data deployment'; RunHook = $true }
        [pscustomobject]@{ Name = 'afterSharePoint'; Aliases = @('sharePointDeployed'); Label = 'After SharePoint PnP provisioning'; RunHook = $true }
        [pscustomobject]@{ Name = 'afterCmrApps'; Aliases = @('cmrAppsDeployed'); Label = 'After CMR app deployment'; RunHook = $false }
        [pscustomobject]@{ Name = 'postDeploy'; Aliases = @(); Label = 'After the postDeploy hook'; RunHook = $true }
        [pscustomobject]@{ Name = 'postDeploySettings'; Aliases = @('postDeploymentSettings'); Label = 'After post-deployment settings'; RunHook = $false }
    )
}

function Resolve-SetupDeploymentOrderStage {
    <#
    .SYNOPSIS
        Resolves a deployment phase name or alias to its descriptor.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param([Parameter()][AllowNull()][string]$Name)
    if ([string]::IsNullOrWhiteSpace($Name)) { return $null }
    $wanted = $Name.Trim()
    $index = 0
    foreach ($phase in @(Get-SetupDeploymentPhaseOrder)) {
        if ($phase.Name -ieq $wanted -or @($phase.Aliases | Where-Object { $_ -ieq $wanted }).Count -gt 0) {
            $entry = [pscustomobject]@{ Name = $phase.Name; Aliases = @($phase.Aliases); Label = $phase.Label; RunHook = [bool]$phase.RunHook; Rank = $index }
            return $entry
        }
        $index++
    }
    return $null
}

function Copy-SetupDeploymentOrderValue {
    <#
    .SYNOPSIS
        Deep-copies hashtables, arrays and scalar setup values.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseOutputTypeCorrectly', '', Justification = 'Deep copy returns ordered dictionaries, arrays and scalar data values matching the input shape.')]
    [CmdletBinding()]
    [OutputType([object])]
    param([Parameter()][AllowNull()][object]$Value)

    if ($Value -is [System.Collections.IDictionary]) {
        $copy = [ordered]@{}
        foreach ($key in $Value.Keys) {
            $copy[[string]$key] = Copy-SetupDeploymentOrderValue -Value $Value[$key]
        }
        return $copy
    }
    if ($Value -is [System.Collections.IEnumerable] -and $Value -isnot [string]) {
        $items = [System.Collections.Generic.List[object]]::new()
        foreach ($item in $Value) { $items.Add((Copy-SetupDeploymentOrderValue -Value $item)) }
        return ,@($items.ToArray())
    }
    return $Value
}

function ConvertTo-SetupDeploymentStepReference {
    <#
    .SYNOPSIS
        Normalizes the spelling of one dependency reference.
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

function Get-SetupDeploymentKindDefinition {
    <#
    .SYNOPSIS
        Returns setup phase defaults for one target kind prefix.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param([Parameter(Mandatory)][string]$Kind)
    $definitions = [ordered]@{
        module      = [pscustomobject]@{ DefaultPhase = 'preDeploy'; MinimumPhase = 'preDeploy'; CategoryRank = 0; Type = 'Module' }
        data        = [pscustomobject]@{ DefaultPhase = 'beforeData'; MinimumPhase = 'preDeploy'; CategoryRank = 1; Type = 'Data' }
        sharepoint  = [pscustomobject]@{ DefaultPhase = 'afterData'; MinimumPhase = 'preDeploy'; CategoryRank = 2; Type = 'SharePoint PnP' }
        codeSite    = [pscustomobject]@{ DefaultPhase = 'afterPublish'; MinimumPhase = 'afterPublish'; CategoryRank = 3; Type = 'Code site' }
        classicSite = [pscustomobject]@{ DefaultPhase = 'afterPublish'; MinimumPhase = 'afterPublish'; CategoryRank = 4; Type = 'Classic site' }
        cmrApp      = [pscustomobject]@{ DefaultPhase = 'afterSharePoint'; MinimumPhase = 'afterPublish'; CategoryRank = 5; Type = 'CMR app' }
        hook        = [pscustomobject]@{ DefaultPhase = 'postDeploy'; MinimumPhase = 'preDeploy'; CategoryRank = -1; Type = 'Hook step' }
    }
    foreach ($key in $definitions.Keys) {
        if ($key -ieq $Kind) { return $definitions[$key] }
    }
    throw "Unknown deployment item kind '$Kind'."
}

function Get-SetupDeploymentHookStageDeploymentPhase {
    <#
    .SYNOPSIS
        Maps a deployment hook stage to its item phase.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][string]$Stage)
    $map = @{
        preDeploy = 'preDeploy'; preImport = 'preImport'; preSolutionImport = 'postImport'; postSolutionImport = 'postImport';
        postImport = 'postImport'; dataMigrations = 'dataMigrations'; postSolutionUpgrade = 'afterUpgrade'; afterUpgrade = 'afterUpgrade';
        afterActivation = 'afterActivation'; afterPublish = 'afterPublish'; beforeData = 'beforeData'; afterData = 'afterData';
        afterSharePoint = 'afterSharePoint'; postDeploy = 'postDeploy'
    }
    foreach ($key in $map.Keys) {
        if ($key -ieq $Stage) { return [string]$map[$key] }
    }
    return ''
}

function Test-SetupDeploymentPerSolutionHookStage {
    <#
    .SYNOPSIS
        Returns whether a deployment hook stage runs once for each solution.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param([Parameter(Mandatory)][string]$Stage)
    return $Stage -in @('preSolutionImport', 'postSolutionImport', 'postSolutionUpgrade')
}

function Get-SetupDeploymentHookPrerequisiteRankLimit {
    <#
    .SYNOPSIS
        Returns the latest phase milestone completed before a hook stage begins.
    #>
    [CmdletBinding()]
    [OutputType([int])]
    param([Parameter(Mandatory)][string]$Stage)
    $phases = @(Get-SetupDeploymentPhaseOrder)
    $phaseName = Get-SetupDeploymentHookStageDeploymentPhase -Stage $Stage
    $phaseRank = -1
    for ($index = 0; $index -lt $phases.Count; $index++) {
        if ($phases[$index].Name -ieq $phaseName) { $phaseRank = $index; break }
    }
    if ($phaseRank -lt 0) { return -1 }
    if (Test-SetupDeploymentPerSolutionHookStage -Stage $Stage) { return [int]$phaseRank - 1 }
    return [int]$phaseRank
}

function Get-SetupDeploymentOrderDependencyList {
    <#
    .SYNOPSIS
        Reads dependsOn from an item entry without throwing for the plan view.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter()][AllowNull()][object]$Entry,
        [Parameter(Mandatory)][string]$Label
    )
    if ($null -eq $Entry -or $Entry -isnot [System.Collections.IDictionary] -or -not $Entry.Contains('dependsOn') -or $null -eq $Entry['dependsOn']) {
        return [pscustomobject]@{ Provided = $false; References = @(); Error = '' }
    }
    $raw = $Entry['dependsOn']
    if ($raw -is [string]) { $raw = @($raw) }
    elseif ($raw -is [System.Collections.IDictionary] -or $raw -isnot [System.Collections.IEnumerable]) {
        return [pscustomobject]@{ Provided = $false; References = @(); Error = "$Label dependsOn must be a string or an array of strings." }
    }
    $references = [System.Collections.Generic.List[string]]::new()
    foreach ($value in @($raw)) {
        if ($value -isnot [string] -or [string]::IsNullOrWhiteSpace($value)) {
            return [pscustomobject]@{ Provided = $false; References = @(); Error = "$Label dependsOn entries must be non-empty strings." }
        }
        $normalized = ConvertTo-SetupDeploymentStepReference -Reference $value
        if (-not $references.Contains($normalized)) { $references.Add($normalized) }
    }
    return [pscustomobject]@{ Provided = $true; References = @($references.ToArray()); Error = '' }
}

function Get-SetupDeploymentOrderDataName {
    <#
    .SYNOPSIS
        Derives the deployment data item name from a configured data entry.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter()][AllowNull()][object]$Entry)
    if ($Entry -is [string]) { return $Entry.Trim() }
    if ($Entry -isnot [System.Collections.IDictionary]) { return '' }
    if ($Entry.Contains('name') -and -not [string]::IsNullOrWhiteSpace([string]$Entry['name'])) { return ([string]$Entry['name']).Trim() }
    if ($Entry.Contains('tableName') -and -not [string]::IsNullOrWhiteSpace([string]$Entry['tableName'])) { return ([string]$Entry['tableName']).Trim() }
    if ($Entry.Contains('fetchXml') -and $Entry['fetchXml'] -is [string] -and -not [string]::IsNullOrWhiteSpace($Entry['fetchXml'])) {
        try {
            [xml]$fetchDocument = $Entry['fetchXml']
            $entities = @($fetchDocument.DocumentElement.ChildNodes | Where-Object { $_.NodeType -eq 'Element' -and $_.LocalName -eq 'entity' })
            if ($entities.Count -eq 1) { return ([string]$entities[0].GetAttribute('name')).Trim() }
        }
        catch { return '' }
    }
    return ''
}

function Get-SetupDeploymentOrderDataNameError {
    <#
    .SYNOPSIS
        Returns the runtime name error for a configured data entry, or an empty string.
    .DESCRIPTION
        Get-AlmDataEntry falls back to tableName only when name is missing or null.
        An explicitly blank or non-string name fails there, so setup must report the
        same configuration instead of previewing the tableName fallback as valid.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter()][AllowNull()][object]$Entry)

    if ($Entry -isnot [System.Collections.IDictionary] -or -not $Entry.Contains('name') -or $null -eq $Entry['name']) {
        return ''
    }
    if ($Entry['name'] -isnot [string] -or [string]::IsNullOrWhiteSpace([string]$Entry['name'])) {
        return "Configuration data entry property 'name' must be a non-empty string."
    }
    return ''
}

function Get-SetupDeploymentOrderTarget {
    <#
    .SYNOPSIS
        Builds configured deployment item targets that can carry dependsOn.
    #>
    [CmdletBinding()]
    [OutputType([object[]])]
    param(
        [Parameter()][AllowNull()][object[]]$DataEntries = @(),
        [Parameter()][AllowNull()][object[]]$Modules = @(),
        [Parameter()][AllowNull()][object[]]$SharePointPnpSets = @(),
        [Parameter()][AllowNull()][object[]]$ClassicSites = @(),
        [Parameter()][AllowNull()][object[]]$SolutionEntries = @(),
        [Parameter()][AllowNull()][object[]]$CmrApps = @()
    )
    $targets = [System.Collections.Generic.List[object]]::new()
    $order = 0
    $dataIndex = 0
    $previousDataNames = [System.Collections.Generic.List[string]]::new()
    foreach ($entry in @($DataEntries)) {
        $name = Get-SetupDeploymentOrderDataName -Entry $entry
        $deps = Get-SetupDeploymentOrderDependencyList -Entry $entry -Label "data:$name"
        $nameError = Get-SetupDeploymentOrderDataNameError -Entry $entry
        if (-not [string]::IsNullOrWhiteSpace($name)) {
            $configuredDependencies = if ($deps.Provided) { @($deps.References) } else { @() }
            # Match Get-AlmDataEntry: entries without dependsOn keep the implicit
            # serial chain, while explicit dependsOn (including @()) replaces it.
            $effectiveDependencies = if ($deps.Provided) { $configuredDependencies } else { @($previousDataNames.ToArray()) }
            $targets.Add([pscustomobject]@{
                    Id = "data:$name"; Kind = 'data'; Label = "Configuration data: $name"; DefaultStage = 'beforeData'
                    DependsOn = @($configuredDependencies); EffectiveDependsOn = @($effectiveDependencies)
                    HasExplicitDependencies = [bool]$deps.Provided; DependencyError = [string]$deps.Error; EntryError = $nameError
                    Section = 'Data'; Index = $dataIndex; SolutionIndex = -1; CodeSiteIndex = -1; RawEntry = $entry; OrderIndex = $order
                })
            $previousDataNames.Add($name)
            $order++
        }
        $dataIndex++
    }
    $moduleIndex = 0
    foreach ($module in @($Modules)) {
        if ($module -is [System.Collections.IDictionary]) {
            $path = [string]$module['path']
            if (-not [string]::IsNullOrWhiteSpace($path)) {
                $normalized = $path.Trim().Replace('\', '/').TrimEnd('/')
                $deps = Get-SetupDeploymentOrderDependencyList -Entry $module -Label "module:$normalized"
                $targets.Add([pscustomobject]@{
                        Id = "module:$normalized"; Kind = 'module'; Label = "Infrastructure module: $normalized"; DefaultStage = 'preDeploy'
                        DependsOn = @($deps.References); HasExplicitDependencies = [bool]$deps.Provided; DependencyError = [string]$deps.Error
                        Section = 'Modules'; Index = $moduleIndex; SolutionIndex = -1; CodeSiteIndex = -1; RawEntry = $module; OrderIndex = $order
                    })
                $order++
            }
        }
        $moduleIndex++
    }
    $setIndex = 0
    foreach ($set in @($SharePointPnpSets)) {
        if ($set -is [System.Collections.IDictionary]) {
            $name = ([string]$set['name']).Trim()
            if (-not [string]::IsNullOrWhiteSpace($name)) {
                $deps = Get-SetupDeploymentOrderDependencyList -Entry $set -Label "sharepoint:$name"
                $targets.Add([pscustomobject]@{
                        Id = "sharepoint:$name"; Kind = 'sharepoint'; Label = "SharePoint PnP templates: $name"; DefaultStage = 'afterData'
                        DependsOn = @($deps.References); HasExplicitDependencies = [bool]$deps.Provided; DependencyError = [string]$deps.Error
                        Section = 'SharePointPnp'; Index = $setIndex; SolutionIndex = -1; CodeSiteIndex = -1; RawEntry = $set; OrderIndex = $order
                    })
                $order++
            }
        }
        $setIndex++
    }
    $classicIndex = 0
    foreach ($site in @($ClassicSites)) {
        if ($site -is [System.Collections.IDictionary]) {
            $name = ([string]$site['name']).Trim()
            if (-not [string]::IsNullOrWhiteSpace($name)) {
                $deps = Get-SetupDeploymentOrderDependencyList -Entry $site -Label "classicSite:$name"
                $targets.Add([pscustomobject]@{
                        Id = "classicSite:$name"; Kind = 'classicSite'; Label = "Classic Power Pages site: $name"; DefaultStage = 'afterPublish'
                        DependsOn = @($deps.References); HasExplicitDependencies = [bool]$deps.Provided; DependencyError = [string]$deps.Error
                        Section = 'ClassicPowerPagesSites'; Index = $classicIndex; SolutionIndex = -1; CodeSiteIndex = -1; RawEntry = $site; OrderIndex = $order
                    })
                $order++
            }
        }
        $classicIndex++
    }
    $solutionIndex = 0
    $seenCodeSitePaths = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    foreach ($solution in @($SolutionEntries)) {
        if ($solution -is [System.Collections.IDictionary]) {
            $solutionName = [string]$solution['name']
            $codeSites = $solution['codeSites']
            if ($codeSites -is [string]) { $codeSites = @($codeSites) }
            $codeSiteIndex = 0
            foreach ($codeSite in @($codeSites)) {
                if ($null -ne $codeSite) {
                    $path = if ($codeSite -is [System.Collections.IDictionary]) { [string]$codeSite['path'] } else { [string]$codeSite }
                    if (-not [string]::IsNullOrWhiteSpace($path)) {
                        $normalized = $path.Trim().Replace('\', '/').TrimEnd('/')
                        if (-not $seenCodeSitePaths.Add($normalized)) { $codeSiteIndex++; continue }
                        $entry = if ($codeSite -is [System.Collections.IDictionary]) { $codeSite } else { $null }
                        $deps = Get-SetupDeploymentOrderDependencyList -Entry $entry -Label "codeSite:$normalized"
                        $targets.Add([pscustomobject]@{
                                Id = "codeSite:$normalized"; Kind = 'codeSite'; Label = "Code site: $normalized ($solutionName)"; DefaultStage = 'afterPublish'
                                DependsOn = @($deps.References); HasExplicitDependencies = [bool]$deps.Provided; DependencyError = [string]$deps.Error
                                Section = 'CodeSite'; Index = -1; SolutionIndex = $solutionIndex; CodeSiteIndex = $codeSiteIndex; RawEntry = $codeSite; OrderIndex = $order
                            })
                        $order++
                    }
                }
                $codeSiteIndex++
            }
        }
        $solutionIndex++
    }
    $cmrIndex = 0
    foreach ($app in @($CmrApps)) {
        $entry = if ($app -is [System.Collections.IDictionary]) { $app } else { $null }
        $appKey = if ($entry) { [string]$entry['key'] } else { [string]$app }
        if (-not [string]::IsNullOrWhiteSpace($appKey)) {
            $appKey = $appKey.Trim()
            $deps = Get-SetupDeploymentOrderDependencyList -Entry $entry -Label "cmrApp:$appKey"
            $targets.Add([pscustomobject]@{
                    Id = "cmrApp:$appKey"; Kind = 'cmrApp'; Label = "CMR app: $appKey"; DefaultStage = 'afterSharePoint'
                    DependsOn = @($deps.References); HasExplicitDependencies = [bool]$deps.Provided; DependencyError = [string]$deps.Error
                    Section = 'CmrApp'; Index = $cmrIndex; SolutionIndex = -1; CodeSiteIndex = -1; RawEntry = $app; OrderIndex = $order
                })
            $order++
        }
        $cmrIndex++
    }
    return @($targets.ToArray())
}

function Get-SetupDeploymentOrderWizardStateSolutions {
    <#
    .SYNOPSIS
        Returns the solution entry collection from either provider wizard-state field.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Returns the configured solution entry collection as one result.')]
    [CmdletBinding()]
    [OutputType([object[]])]
    param([Parameter(Mandatory)][pscustomobject]$WizardState)
    $container = Get-OptionalObjectPropertyValue -InputObject $WizardState -PropertyName 'SolutionData'
    if ($null -eq $container) { $container = Get-OptionalObjectPropertyValue -InputObject $WizardState -PropertyName 'SolutionResult' }
    if ($null -eq $container) { return @() }
    $solutions = Get-OptionalObjectPropertyValue -InputObject $container -PropertyName 'Solutions'
    return @($solutions)
}

function Get-SetupDeploymentOrderCmrApps {
    <#
    .SYNOPSIS
        Returns the configured CMR app entries from new or legacy wizard-state shapes.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Returns the configured CMR app collection as one result.')]
    [CmdletBinding()]
    [OutputType([object[]])]
    param([Parameter(Mandatory)][pscustomobject]$WizardState)

    $cmr = Get-OptionalObjectPropertyValue -InputObject $WizardState -PropertyName 'Cmr'
    if ($null -ne $cmr) {
        $apps = Get-OptionalObjectPropertyValue -InputObject $cmr -PropertyName 'Apps'
        if ($null -ne $apps) { return @($apps) }
        return @()
    }
    $wizardCmrApps = Get-OptionalObjectPropertyValue -InputObject $WizardState -PropertyName 'CmrApps'
    if ($null -ne $wizardCmrApps) { return @($wizardCmrApps) }
    $settings = Get-OptionalObjectPropertyValue -InputObject $WizardState -PropertyName 'ConfigurationSettings'
    if ($settings -is [System.Collections.IDictionary] -and $settings.Contains('cmrApps')) {
        return @($settings['cmrApps'])
    }
    return @()
}

function Get-SetupDeploymentOrderTargetFromWizardState {
    <#
    .SYNOPSIS
        Builds deployment dependency targets from current guided setup state.
    #>
    [CmdletBinding()]
    [OutputType([object[]])]
    param([Parameter(Mandatory)][pscustomobject]$WizardState)
    $dataEntries = @((Get-OptionalObjectPropertyValue -InputObject $WizardState -PropertyName 'DataEntries'))
    $modulesValue = Get-OptionalObjectPropertyValue -InputObject $WizardState -PropertyName 'Modules'
    $modules = @((Get-OptionalObjectPropertyValue -InputObject $modulesValue -PropertyName 'Modules'))
    $pnpValue = Get-OptionalObjectPropertyValue -InputObject $WizardState -PropertyName 'SharePointPnp'
    $sets = @((Get-OptionalObjectPropertyValue -InputObject $pnpValue -PropertyName 'Sets'))
    $classic = @((Get-OptionalObjectPropertyValue -InputObject $WizardState -PropertyName 'ClassicPowerPagesSites'))
    $solutions = @(Get-SetupDeploymentOrderWizardStateSolutions -WizardState $WizardState)
    $cmrApps = @(Get-SetupDeploymentOrderCmrApps -WizardState $WizardState)
    return Get-SetupDeploymentOrderTarget -DataEntries $dataEntries -Modules $modules -SharePointPnpSets $sets -ClassicSites $classic -SolutionEntries $solutions -CmrApps $cmrApps
}

function Get-SetupDeploymentOrderHookStageEntry {
    <#
    .SYNOPSIS
        Reads one hook stage into raw entry details for setup plans and ordering.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Returns all hook entries in one stage as a collection.')]
    [CmdletBinding()]
    [OutputType([object[]])]
    param(
        [Parameter()][AllowNull()][pscustomobject]$AssetsAndHooks,
        [Parameter(Mandatory)][string]$Stage
    )
    $result = [System.Collections.Generic.List[object]]::new()
    if ($null -eq $AssetsAndHooks -or $null -eq $AssetsAndHooks.Hooks -or -not $AssetsAndHooks.Hooks.Contains($Stage)) {
        return @()
    }
    $entries = @($AssetsAndHooks.Hooks[$Stage])
    for ($index = 0; $index -lt $entries.Count; $index++) {
        $entry = $entries[$index]
        $detail = ConvertTo-SetupDeploymentHookEntryDetail -Entry $entry
        $isNamed = [bool]$detail.Named
        $depsResult = if ($entry -is [System.Collections.IDictionary] -and $isNamed) {
            Get-SetupDeploymentOrderDependencyList -Entry $entry -Label "hook:$($detail.Name)"
        }
        else {
            [pscustomobject]@{ Provided = $false; References = @(); Error = '' }
        }
        $hasExplicit = [bool]($entry -is [System.Collections.IDictionary] -and $isNamed -and $entry.Contains('dependsOn') -and $null -ne $entry['dependsOn'])
        $result.Add([pscustomobject]@{
                Stage                   = $Stage
                Index                   = $index
                Entry                   = $entry
                Detail                  = $detail
                Name                    = [string]$detail.Name
                Script                  = [string]$detail.Script
                DependsOn               = @($depsResult.References)
                HasExplicitDependencies = $hasExplicit
                DependencyError         = [string]$depsResult.Error
            })
    }
    return @($result.ToArray())
}

function Get-SetupDeploymentHookStageEntryOrder {
    <#
    .SYNOPSIS
        Returns one hook stage's raw entries in dependency-respecting execution order.
    #>
    [CmdletBinding()]
    [OutputType([object[]])]
    param(
        [Parameter()][AllowNull()][pscustomobject]$AssetsAndHooks,
        [Parameter(Mandatory)][string]$Stage,
        [Parameter()][AllowNull()][System.Collections.Generic.List[object]]$Issues = $null
    )
    $entries = @(Get-SetupDeploymentOrderHookStageEntry -AssetsAndHooks $AssetsAndHooks -Stage $Stage)
    if ($entries.Count -eq 0) { return @() }
    $namedInStage = @{}
    foreach ($entry in $entries) {
        if (-not [string]::IsNullOrWhiteSpace($entry.Name)) { $namedInStage[$entry.Name] = $entry }
    }
    $entryOperation = Get-SetupDeploymentHookStageOperation -Stage $Stage
    $prerequisites = @{}
    $previousIndex = $null
    foreach ($entry in $entries) {
        $dependencies = [System.Collections.Generic.List[int]]::new()
        if ($entry.HasExplicitDependencies) {
            foreach ($dependency in @($entry.DependsOn)) {
                $normalizedDependency = ConvertTo-SetupDeploymentStepReference -Reference ([string]$dependency)
                if ($normalizedDependency -match '^(?i)hook:\*$') {
                    if ($entryOperation -ne 'Deployment') { continue }
                    foreach ($candidate in $entries) {
                        if ($candidate.Index -ne $entry.Index -and -not $dependencies.Contains([int]$candidate.Index)) {
                            $dependencies.Add([int]$candidate.Index)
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
                if (-not $targetName -or $targetName -ieq $entry.Name) { continue }
                if ($namedInStage.Contains($targetName)) {
                    $dependencyIndex = [int]$namedInStage[$targetName].Index
                    if ($dependencyIndex -ne [int]$entry.Index -and -not $dependencies.Contains($dependencyIndex)) {
                        $dependencies.Add($dependencyIndex)
                    }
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
    while ($ordered.Count -lt $entries.Count) {
        $progress = $false
        foreach ($entry in $entries) {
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
            $pending = @($entries | Where-Object { -not $emitted.Contains([int]$_.Index) } | ForEach-Object {
                    if ($_.Detail.Named -and -not [string]::IsNullOrWhiteSpace($_.Name)) { $_.Name } else { $_.Script }
                })
            if ($null -ne $Issues) {
                $Issues.Add([pscustomobject]@{ Severity = 'Error'; Area = 'Dependency'; Stage = $Stage; Path = ''; Message = "Hook stage '$Stage' entries have unresolved dependencies: $($pending -join ', ')." })
            }
            foreach ($entry in $entries) {
                if (-not $emitted.Contains([int]$entry.Index)) {
                    $ordered.Add($entry)
                    $null = $emitted.Add([int]$entry.Index)
                }
            }
            break
        }
    }
    return @($ordered.ToArray())
}

function Get-SetupDeploymentOrderNamedHookEntry {
    <#
    .SYNOPSIS
        Lists named hook entries across configured hook stages.
    #>
    [CmdletBinding()]
    [OutputType([object[]])]
    param([Parameter()][AllowNull()][pscustomobject]$AssetsAndHooks)
    $result = [System.Collections.Generic.List[object]]::new()
    if ($null -eq $AssetsAndHooks -or $null -eq $AssetsAndHooks.Hooks) { return @() }
    foreach ($stage in @($AssetsAndHooks.Hooks.Keys)) {
        foreach ($entry in @(Get-SetupDeploymentOrderHookStageEntry -AssetsAndHooks $AssetsAndHooks -Stage ([string]$stage))) {
            if (-not $entry.Detail.Named) { continue }
            $result.Add([pscustomobject]@{
                    Stage                   = [string]$stage
                    Index                   = $entry.Index
                    Entry                   = $entry.Entry
                    Name                    = $entry.Name
                    Script                  = $entry.Script
                    DependsOn               = @($entry.DependsOn)
                    DependencyError         = $entry.DependencyError
                    HasExplicitDependencies = $entry.HasExplicitDependencies
                })
        }
    }
    return @($result.ToArray())
}

function Get-SetupDeploymentOrderResolvedPlan {
    <#
    .SYNOPSIS
        Resolves setup item targets and hook entries to phases and ordering.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter()][AllowNull()][object[]]$Targets = @(),
        [Parameter()][AllowNull()][pscustomobject]$AssetsAndHooks,
        [Parameter()][string[]]$Solutions = @()
    )
    $solutionNames = @($Solutions | ForEach-Object { [string]$_ })
    $issues = [System.Collections.Generic.List[object]]::new()
    $phaseOrder = @(Get-SetupDeploymentPhaseOrder)
    $phaseRank = @{}
    for ($rank = 0; $rank -lt $phaseOrder.Count; $rank++) { $phaseRank[$phaseOrder[$rank].Name] = $rank }
    $nodes = [System.Collections.Generic.List[object]]::new()
    foreach ($target in @($Targets)) {
        $definition = Get-SetupDeploymentKindDefinition -Kind $target.Kind
        $configuredDependencies = @($target.DependsOn)
        $effectiveDependencies = if ($target.PSObject.Properties['EffectiveDependsOn']) { @($target.EffectiveDependsOn) } else { $configuredDependencies }
        $nodes.Add([pscustomobject]@{
                Id = [string]$target.Id; Kind = [string]$target.Kind; IsHook = $false; Name = ''; Operation = 'Deployment'
                Label = [string]$target.Label; DependsOn = @($configuredDependencies); EffectiveDependsOn = @($effectiveDependencies)
                HasExplicitDependencies = [bool]$target.HasExplicitDependencies
                DefaultPhase = [string]$definition.DefaultPhase; DefaultRank = [int]$phaseRank[[string]$definition.DefaultPhase]
                MinimumRank = [int]$phaseRank[[string]$definition.MinimumPhase]; CategoryRank = [int]$definition.CategoryRank
                OrderIndex = [int]$target.OrderIndex; Target = $target; Entry = $target.RawEntry; Stage = ''; HookSlot = ''
                HookSlotRank = -1; Slot = ''; SlotRank = -1; ResolvedDependencies = @(); ResolvedDependsOn = @()
            })
    }
    if ($null -ne $AssetsAndHooks) {
        $normalizedHooks = Get-SetupDeploymentHookConfigurationIssue -Configuration $AssetsAndHooks
        foreach ($hookIssue in @($normalizedHooks)) {
            if ($hookIssue -and $hookIssue.Severity -eq 'Error') { $issues.Add($hookIssue) }
        }
    }
    if ($null -ne $AssetsAndHooks -and $null -ne $AssetsAndHooks.Hooks) {
        foreach ($stage in @($AssetsAndHooks.Hooks.Keys)) {
            $stageName = [string]$stage
            $operation = Get-SetupDeploymentHookStageOperation -Stage $stageName
            if (-not $operation) { continue }
            foreach ($hookEntry in @(Get-SetupDeploymentOrderHookStageEntry -AssetsAndHooks $AssetsAndHooks -Stage $stageName)) {
                $name = if ($hookEntry.Detail.Named) { [string]$hookEntry.Name } else { '' }
                if ($hookEntry.DependencyError) {
                    $issues.Add([pscustomobject]@{ Severity = 'Error'; Area = 'Hook'; Stage = $stageName; Path = $name; Message = $hookEntry.DependencyError })
                }
                $hookId = if (-not [string]::IsNullOrWhiteSpace($name)) { "hook:$name" } else { "hook:unnamed:$($stageName):$($hookEntry.Index)" }
                $deploymentPhase = Get-SetupDeploymentHookStageDeploymentPhase -Stage $stageName
                $slotRank = if ($operation -eq 'Deployment' -and $deploymentPhase) { [int]$phaseRank[$deploymentPhase] } else { -1 }
                $nodes.Add([pscustomobject]@{
                        Id = $hookId; Kind = 'hook'; IsHook = $true; Name = $name; Operation = $operation
                        Label = if ([string]::IsNullOrWhiteSpace($name)) { 'Hook step: (unnamed step)' } else { "Hook step: $name" }
                        DependsOn = @($hookEntry.DependsOn); EffectiveDependsOn = @($hookEntry.DependsOn)
                        HasExplicitDependencies = [bool]$hookEntry.HasExplicitDependencies
                        DefaultPhase = $deploymentPhase; DefaultRank = $slotRank; MinimumRank = 0; CategoryRank = -1
                        OrderIndex = [int]$hookEntry.Index; Target = $null; Entry = $hookEntry.Entry; Stage = $stageName; HookSlot = $deploymentPhase
                        HookSlotRank = $slotRank; Slot = $deploymentPhase; SlotRank = $slotRank; ResolvedDependencies = @(); ResolvedDependsOn = @()
                    })
            }
            $null = @(Get-SetupDeploymentHookStageEntryOrder -AssetsAndHooks $AssetsAndHooks -Stage $stageName -Issues $issues)
        }
    }
    $itemIndex = @{}
    foreach ($node in @($nodes | Where-Object { -not $_.IsHook })) {
        if ($itemIndex.ContainsKey($node.Id)) {
            $issues.Add([pscustomobject]@{ Severity = 'Error'; Area = 'Dependency'; Stage = ''; Path = $node.Id; Message = "Deployment step identifier '$($node.Id)' is configured more than once." })
            continue
        }
        $itemIndex[$node.Id] = $node
    }
    $hookById = @{}
    $hookByName = @{}
    foreach ($node in @($nodes | Where-Object { $_.IsHook })) {
        $hookById[$node.Id] = $node
        if (-not [string]::IsNullOrWhiteSpace($node.Name)) { $hookByName[$node.Name] = $node }
    }
    $resolveReference = {
        param($reference, $source)
        $normalized = ConvertTo-SetupDeploymentStepReference -Reference $reference
        if ($normalized -match '^(?i)phase:(.+)$') {
            $phase = Resolve-SetupDeploymentOrderStage -Name $Matches[1]
            if ($null -eq $phase) { throw "Dependency '$reference' names unknown deployment phase '$($Matches[1])'." }
            return @([pscustomobject]@{ Kind = 'phase'; Id = "phase:$($phase.Name)"; Slot = $phase.Name; SlotRank = [int]$phaseRank[$phase.Name]; Node = $null })
        }
        if ($normalized -match '^(?i)solution:(.*)$') {
            $name = $Matches[1].Trim()
            if ($name -eq '*') {
                if (@($solutionNames).Count -eq 0) { throw "Dependency '$reference' matches no configured solutions." }
                if ($source.IsHook) {
                    $rankLimit = Get-SetupDeploymentHookPrerequisiteRankLimit -Stage $source.Stage
                    if ([int]$phaseRank['postImport'] -gt $rankLimit) {
                        if (Test-SetupDeploymentPerSolutionHookStage -Stage $source.Stage) {
                            throw "Hook entry '$($source.Name)' at stage '$($source.Stage)' cannot depend on phase 'postImport' because per-solution hooks run before that milestone completes for every solution."
                        }
                        throw "Hook entry '$($source.Name)' at stage '$($source.Stage)' cannot depend on later phase 'postImport'."
                    }
                }
                return @([pscustomobject]@{ Kind = 'phase'; Id = 'solution:*'; Slot = 'postImport'; SlotRank = [int]$phaseRank['postImport']; Node = $null })
            }
            if (@($solutionNames | Where-Object { $_ -ieq $name }).Count -eq 0) { throw "Dependency '$reference' does not match a configured solution." }
            return @([pscustomobject]@{ Kind = 'phase'; Id = "solution:$name"; Slot = 'postImport'; SlotRank = [int]$phaseRank['postImport']; Node = $null })
        }
        if ($normalized -match '^(?i)(module|data|sharepoint|codeSite|classicSite|cmrApp|hook):\*(.*)$') {
            $kind = $Matches[1].ToLowerInvariant()
            if ($Matches[2] -ne '') { throw "Dependency '$reference' is not a valid wildcard reference. Use '${kind}:*'." }
            $matched = if ($kind -eq 'hook') { @($hookById.Values | Where-Object { $_.Operation -eq 'Deployment' }) } else { @($itemIndex.Values | Where-Object { $_.Kind -eq $kind }) }
            if ($source -and $source.Id -match "^(?i)${kind}:") { $matched = @($matched | Where-Object { $_.Id -ine $source.Id }) }
            if ($matched.Count -eq 0) { throw "Dependency '$reference' matches no configured deployment steps." }
            return @($matched | ForEach-Object { [pscustomobject]@{ Kind = 'node'; Id = $_.Id; Slot = $_.Slot; SlotRank = $_.SlotRank; Node = $_ } })
        }
        if ($normalized -match '^(?i)hook:(.+)$') {
            $hookName = $Matches[1]
            if (-not $hookByName.ContainsKey($hookName)) { throw "Hook dependency '$reference' names unknown hook entry '$hookName'." }
            $hook = $hookByName[$hookName]
            return @([pscustomobject]@{ Kind = 'node'; Id = $hook.Id; Slot = $hook.HookSlot; SlotRank = $hook.HookSlotRank; Node = $hook })
        }
        if ($normalized -match '^(?i)(module|data|sharepoint|codeSite|classicSite|cmrApp):(.+)$') {
            if (-not $itemIndex.ContainsKey($normalized)) { throw "Dependency '$reference' names unknown deployment step '$normalized'." }
            $node = $itemIndex[$normalized]
            return @([pscustomobject]@{ Kind = 'node'; Id = $node.Id; Slot = $node.Slot; SlotRank = $node.SlotRank; Node = $node })
        }
        if ($normalized -notmatch ':') {
            if ($source.IsHook) {
                if (-not $hookByName.ContainsKey($normalized)) { throw "Hook entry '$($source.Name)' depends on unknown hook '$normalized'." }
                $hook = $hookByName[$normalized]
                return @([pscustomobject]@{ Kind = 'node'; Id = $hook.Id; Slot = $hook.HookSlot; SlotRank = $hook.HookSlotRank; Node = $hook })
            }
            if ($itemIndex.ContainsKey("data:$normalized")) {
                $node = $itemIndex["data:$normalized"]
                return @([pscustomobject]@{ Kind = 'node'; Id = $node.Id; Slot = $node.Slot; SlotRank = $node.SlotRank; Node = $node })
            }
            if ($hookById.ContainsKey("hook:$normalized")) {
                if ($source.Kind -eq 'data') {
                    # Get-AlmDataEntry treats a bare data-job dependency as another
                    # data job only; hooks need the qualified form there.
                    throw "Dependency '$reference' names a hook. Use 'hook:$normalized' for a hook step."
                }
                $hook = $hookById["hook:$normalized"]
                return @([pscustomobject]@{ Kind = 'node'; Id = $hook.Id; Slot = $hook.HookSlot; SlotRank = $hook.HookSlotRank; Node = $hook })
            }
        }
        throw "Dependency '$reference' is not a recognized deployment step or phase."
    }
    foreach ($node in $nodes) {
        $resolved = [System.Collections.Generic.List[object]]::new()
        $effectiveDependencies = if ($node.PSObject.Properties['EffectiveDependsOn']) { @($node.EffectiveDependsOn) } else { @($node.DependsOn) }
        foreach ($reference in $effectiveDependencies) {
            try {
                foreach ($target in @(& $resolveReference $reference $node)) {
                    if ($target.Kind -eq 'node' -and $target.Id -ieq $node.Id) { throw "Deployment step '$($node.Id)' must not depend on itself." }
                    if ($target.Kind -eq 'node' -and $target.Node.IsHook) {
                        if ($node.IsHook) {
                            if ($node.Operation -ne $target.Node.Operation) { throw "Hook entry '$($node.Name)' cannot depend on '$($target.Node.Name)' in a different operation family." }
                            if ((Get-SetupDeploymentHookStageRank -Stage $target.Node.Stage) -gt (Get-SetupDeploymentHookStageRank -Stage $node.Stage)) { throw "Hook entry '$($node.Name)' cannot depend on later-stage hook entry '$($target.Node.Name)'." }
                        }
                        elseif ($target.Node.Operation -ne 'Deployment') { throw "Deployment step '$($node.Id)' cannot depend on hook '$($target.Node.Name)' in a different operation family." }
                    }
                    $resolved.Add([pscustomobject]@{ Reference = $reference; Target = $target })
                }
            }
            catch {
                $issues.Add([pscustomobject]@{ Severity = 'Error'; Area = 'Dependency'; Stage = $node.Stage; Path = if ($node.IsHook) { $node.Name } else { $node.Id }; Message = $_.Exception.Message })
            }
        }
        $node.ResolvedDependencies = @($resolved.ToArray())
    }
    $state = @{}
    $slotMemo = @{}
    $resolveNode = $null
    $resolveNode = {
        param($node)
        if ($slotMemo.ContainsKey($node.Id)) { return $slotMemo[$node.Id] }
        if ($state.ContainsKey($node.Id) -and $state[$node.Id] -eq 'visiting') {
            $issues.Add([pscustomobject]@{ Severity = 'Error'; Area = 'Dependency'; Stage = $node.Stage; Path = if ($node.IsHook) { $node.Name } else { $node.Id }; Message = "Deployment step dependencies contain a cycle involving '$($node.Id)'." })
            return 0
        }
        $state[$node.Id] = 'visiting'
        $required = [System.Collections.Generic.List[int]]::new()
        if ($node.IsHook) { $required.Add([int]$node.HookSlotRank) }
        elseif (-not $node.HasExplicitDependencies -or @($node.ResolvedDependencies).Count -eq 0) { $required.Add([int]$node.DefaultRank) }
        foreach ($resolved in @($node.ResolvedDependencies)) {
            $target = $resolved.Target
            if ($target.Kind -eq 'phase') {
                if ($node.IsHook) {
                    $rankLimit = Get-SetupDeploymentHookPrerequisiteRankLimit -Stage $node.Stage
                    if ($target.SlotRank -gt $rankLimit) {
                        if (Test-SetupDeploymentPerSolutionHookStage -Stage $node.Stage) {
                            $issues.Add([pscustomobject]@{ Severity = 'Error'; Area = 'Dependency'; Stage = $node.Stage; Path = $node.Name; Message = "Hook entry '$($node.Name)' at stage '$($node.Stage)' cannot depend on phase '$($target.Slot)' because per-solution hooks run before that milestone completes for every solution." })
                        }
                        else {
                            $issues.Add([pscustomobject]@{ Severity = 'Error'; Area = 'Dependency'; Stage = $node.Stage; Path = $node.Name; Message = "Hook entry '$($node.Name)' at stage '$($node.Stage)' cannot depend on later phase '$($target.Slot)'." })
                        }
                    }
                }
                else { $required.Add([int]$target.SlotRank) }
                continue
            }
            $targetNode = $target.Node
            $targetRank = & $resolveNode $targetNode
            if ($node.IsHook) {
                if (-not $targetNode.IsHook -and $targetRank -ge $node.HookSlotRank) {
                    $issues.Add([pscustomobject]@{ Severity = 'Error'; Area = 'Dependency'; Stage = $node.Stage; Path = $node.Name; Message = "Hook entry '$($node.Name)' at stage '$($node.Stage)' cannot depend on deployment step '$($targetNode.Id)' because hooks run before items in the same or later phase." })
                }
                continue
            }
            if ($target.Kind -eq 'node' -and $targetNode.IsHook -and $targetNode.Operation -ne 'Deployment') { continue }
            $required.Add($targetRank)
        }
        $state[$node.Id] = 'done'
        if ($node.IsHook) {
            $finalRank = [int]$node.HookSlotRank
            if ($finalRank -lt 0) { $slotMemo[$node.Id] = 0; return 0 }
        }
        else {
            $finalRank = if ($required.Count -gt 0) { ($required | Measure-Object -Maximum).Maximum } else { [int]$node.DefaultRank }
            if ($finalRank -lt $node.MinimumRank) {
                $minimumName = $phaseOrder[$node.MinimumRank].Name
                $slotName = $phaseOrder[$finalRank].Name
                $issues.Add([pscustomobject]@{ Severity = 'Error'; Area = 'Dependency'; Stage = ''; Path = $node.Id; Message = "Deployment step '$($node.Id)' cannot run in phase '$slotName'; its earliest allowed phase is '$minimumName'." })
                $finalRank = $node.MinimumRank
            }
            $node.SlotRank = [int]$finalRank
            $node.Slot = $phaseOrder[$finalRank].Name
        }
        $slotMemo[$node.Id] = [int]$finalRank
        return [int]$finalRank
    }
    foreach ($node in @($nodes | Where-Object { -not $_.IsHook -or $_.Operation -eq 'Deployment' })) {
        $null = & $resolveNode $node
    }
    $resolvedItems = [System.Collections.Generic.List[object]]::new()
    foreach ($node in @($nodes | Where-Object { -not $_.IsHook })) {
        $ids = [System.Collections.Generic.List[string]]::new()
        foreach ($resolved in @($node.ResolvedDependencies)) {
            if ($resolved.Target.Kind -eq 'node') { $ids.Add($resolved.Target.Node.Id) }
        }
        $node.ResolvedDependsOn = @($ids.ToArray())
        $resolvedItems.Add($node)
    }
    $orderedByPhase = [ordered]@{}
    foreach ($phase in $phaseOrder) {
        $rank = [int]$phaseRank[$phase.Name]
        $phaseItems = @($resolvedItems | Where-Object { $_.SlotRank -eq $rank } | Sort-Object CategoryRank, OrderIndex)
        $remaining = [System.Collections.Generic.List[object]]::new()
        foreach ($item in $phaseItems) { $remaining.Add($item) }
        $ordered = [System.Collections.Generic.List[object]]::new()
        $done = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
        while ($remaining.Count -gt 0) {
            $picked = $null
            foreach ($candidate in @($remaining)) {
                $pending = @($candidate.ResolvedDependsOn | Where-Object {
                        $dep = $itemIndex[[string]$_]
                        $null -ne $dep -and $dep.SlotRank -eq $candidate.SlotRank -and -not $done.Contains([string]$_)
                    })
                if ($pending.Count -eq 0) { $picked = $candidate; break }
            }
            if ($null -eq $picked) {
                $issues.Add([pscustomobject]@{ Severity = 'Error'; Area = 'Dependency'; Stage = ''; Path = ''; Message = "Deployment step dependencies contain an unresolved same-phase cycle in phase '$($phase.Name)'." })
                break
            }
            $ordered.Add($picked)
            $null = $done.Add($picked.Id)
            [void]$remaining.Remove($picked)
        }
        $orderedByPhase[$phase.Name] = @($ordered.ToArray())
    }
    return [pscustomobject]@{ Items = @($resolvedItems.ToArray()); ItemsByPhase = $orderedByPhase; Hooks = @($nodes | Where-Object { $_.IsHook }); Issues = @($issues.ToArray()) }
}

function Get-SetupDeploymentOrderPlan {
    <#
    .SYNOPSIS
        Builds the effective deployment plan rows shown by guided setup.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Returns the ordered deployment plan rows as one collection.')]
    [CmdletBinding()]
    [OutputType([object[]])]
    param(
        [Parameter()][AllowNull()][object[]]$Targets = @(),
        [Parameter()][AllowNull()][pscustomobject]$AssetsAndHooks,
        [Parameter()][string[]]$Solutions = @()
    )
    $resolved = Get-SetupDeploymentOrderResolvedPlan -Targets $Targets -AssetsAndHooks $AssetsAndHooks -Solutions $Solutions
    $rows = [System.Collections.Generic.List[object]]::new()
    $add = { param($step, $type, $runsAt, $position, $waits) $rows.Add([pscustomobject]@{ Step = $step; Type = $type; RunsAt = $runsAt; Position = $position; WaitsFor = $waits }) }
    & $add 'Preflight validation' 'Built-in' 'Before deployment' 'Required' ''
    & $add 'Dynamics 365 apps' 'Built-in' 'Before deployment' 'Required' ''
    & $add 'Pre-deployment settings' 'Built-in' 'Before deployment' 'Required' ''
    $orderedHooksByPhase = @{}
    foreach ($phase in @(Get-SetupDeploymentPhaseOrder)) { $orderedHooksByPhase[$phase.Name] = [System.Collections.Generic.List[object]]::new() }
    $orderedPerSolutionHooksByStage = @{
        preSolutionImport  = [System.Collections.Generic.List[object]]::new()
        postSolutionImport = [System.Collections.Generic.List[object]]::new()
        postSolutionUpgrade = [System.Collections.Generic.List[object]]::new()
    }
    if ($null -ne $AssetsAndHooks -and $null -ne $AssetsAndHooks.Hooks) {
        foreach ($stage in @($AssetsAndHooks.Hooks.Keys)) {
            $stageName = [string]$stage
            if ((Get-SetupDeploymentHookStageOperation -Stage $stageName) -ne 'Deployment') { continue }
            $stageRank = Get-SetupDeploymentHookStageRank -Stage $stageName
            $entryOrder = 0
            $isPerSolution = Test-SetupDeploymentPerSolutionHookStage -Stage $stageName
            $phaseName = if ($isPerSolution) { '' } else { Get-SetupDeploymentHookStageDeploymentPhase -Stage $stageName }
            if (-not $isPerSolution -and (-not $phaseName -or -not $orderedHooksByPhase.ContainsKey($phaseName))) { continue }
            foreach ($hookEntry in @(Get-SetupDeploymentHookStageEntryOrder -AssetsAndHooks $AssetsAndHooks -Stage $stageName)) {
                if (-not $hookEntry.Detail.Named) { continue }
                $hookRow = [pscustomobject]@{ StageRank = $stageRank; EntryOrder = $entryOrder; Entry = $hookEntry }
                if ($isPerSolution) {
                    $orderedPerSolutionHooksByStage[$stageName].Add($hookRow)
                }
                else {
                    $orderedHooksByPhase[$phaseName].Add($hookRow)
                }
                $entryOrder++
            }
        }
    }
    $addHookStepRows = {
        param([AllowNull()][object[]]$HookRows = @(), [Parameter(Mandatory)][string]$RunsAt)
        foreach ($orderedHook in @($HookRows | Sort-Object StageRank, EntryOrder)) {
            $hook = $orderedHook.Entry
            $hookName = if ([string]::IsNullOrWhiteSpace($hook.Name)) { '(unnamed step)' } else { $hook.Name }
            & $add "Hook step: $hookName" 'Hook step' $RunsAt 'Custom' (@($hook.DependsOn) -join ', ')
        }
    }
    foreach ($phase in @(Get-SetupDeploymentPhaseOrder)) {
        if ($phase.Name -eq 'preImport') { & $add 'Prepare solution packages' 'Built-in' 'Before solution import' 'Required' '' }
        if ($phase.RunHook) { & $add "Hook: $($phase.Name)" 'Hook' $phase.Label 'Default' '' }
        & $addHookStepRows -HookRows @($orderedHooksByPhase[$phase.Name]) -RunsAt $phase.Label
        foreach ($item in @($resolved.ItemsByPhase[$phase.Name])) {
            $position = if ($item.HasExplicitDependencies) { 'Custom' } else { 'Default' }
            $type = (Get-SetupDeploymentKindDefinition -Kind $item.Kind).Type
            & $add $item.Label $type $phase.Label $position (@($item.DependsOn) -join ', ')
        }
        switch ($phase.Name) {
            'preImport' {
                # Per-solution import hooks run inside the staging loop around each
                # solution import, after preImport hooks/items and before postImport.
                & $addHookStepRows -HookRows @($orderedPerSolutionHooksByStage['preSolutionImport']) -RunsAt 'Before each solution is staged'
                & $add 'Stage solutions' 'Built-in' 'Solution import' 'Required' ''
                & $addHookStepRows -HookRows @($orderedPerSolutionHooksByStage['postSolutionImport']) -RunsAt 'After each solution is staged'
            }
            'dataMigrations' {
                & $add 'Apply solution upgrades' 'Built-in' 'Solution upgrade' 'Required' ''
                & $addHookStepRows -HookRows @($orderedPerSolutionHooksByStage['postSolutionUpgrade']) -RunsAt 'After each managed solution upgrade'
            }
            'afterUpgrade' { & $add 'Activate processes' 'Built-in' 'Process activation' 'Required' '' }
            'afterActivation' { & $add 'Publish customizations' 'Built-in' 'Publish' 'Required' '' }
            'afterSharePoint' { & $add 'Deploy CMR apps' 'Built-in' 'CMR apps' 'Required' '' }
            'postDeploy' {
                & $add 'Post-deployment settings' 'Built-in' 'After post-deployment hook' 'Required' ''
            }
            'postDeploySettings' {
                & $add 'Verify managed identities' 'Built-in' 'After deployment changes' 'Required' ''
            }
        }
    }
    return @($rows.ToArray())
}

function Get-SetupDeploymentOrderIssue {
    <#
    .SYNOPSIS
        Validates deployment item dependencies and hook configuration in setup state.
    #>
    [CmdletBinding()]
    [OutputType([object[]])]
    param(
        [Parameter(Mandatory)][pscustomobject]$WizardState,
        [Parameter()][string]$RepositoryRoot = '',
        [Parameter()][AllowEmptyCollection()][string[]]$Assets = @(),
        [Parameter()][AllowEmptyCollection()][string[]]$DataPath = @(),
        [Parameter()][AllowNull()][pscustomobject]$AssetsAndHooks = $null
    )
    $issues = [System.Collections.Generic.List[object]]::new()
    $targets = @(Get-SetupDeploymentOrderTargetFromWizardState -WizardState $WizardState)
    foreach ($target in $targets) {
        if (-not [string]::IsNullOrWhiteSpace([string]$target.DependencyError)) {
            $issues.Add([pscustomobject]@{ Severity = 'Error'; Path = "dependsOn.$($target.Id)"; Message = [string]$target.DependencyError })
        }
        if ($target.PSObject.Properties['EntryError'] -and -not [string]::IsNullOrWhiteSpace([string]$target.EntryError)) {
            $issues.Add([pscustomobject]@{ Severity = 'Error'; Path = [string]$target.Id; Message = [string]$target.EntryError })
        }
    }
    $effectiveHooks = if ($null -ne $AssetsAndHooks) { $AssetsAndHooks } else { Get-OptionalObjectPropertyValue -InputObject $WizardState -PropertyName 'AssetsAndHooks' }
    $solutions = @(Get-SetupDeploymentOrderWizardStateSolutions -WizardState $WizardState | ForEach-Object { [string](Get-OptionalObjectPropertyValue -InputObject $_ -PropertyName 'name') } | Where-Object { $_ })
    $plan = Get-SetupDeploymentOrderResolvedPlan -Targets $targets -AssetsAndHooks $effectiveHooks -Solutions $solutions
    foreach ($issue in @($plan.Issues)) {
        if ($issue.Area -eq 'Hook') { continue }
        $issues.Add([pscustomobject]@{ Severity = [string]$issue.Severity; Path = if ($issue.Path) { "dependsOn.$($issue.Path)" } else { 'dependsOn' }; Message = [string]$issue.Message })
    }
    if ($null -ne $effectiveHooks) {
        $effectiveAssets = @($Assets | Where-Object { -not [string]::IsNullOrWhiteSpace([string]$_) })
        if ($effectiveAssets.Count -eq 0) {
            $effectiveAssets = @(Get-OptionalObjectPropertyValue -InputObject $effectiveHooks -PropertyName 'Assets' | Where-Object { -not [string]::IsNullOrWhiteSpace([string]$_) })
        }
        $hookContext = [pscustomobject]@{ Assets = @($effectiveAssets); Hooks = $effectiveHooks.Hooks }
        if (-not [string]::IsNullOrWhiteSpace($RepositoryRoot)) {
            $hookIssues = @(Get-SetupDeploymentAssetAndHookIssue -RepositoryRoot $RepositoryRoot -Configuration $hookContext -DataPath $DataPath)
        }
        else {
            $hookIssues = @(Get-SetupDeploymentHookConfigurationIssue -Configuration $effectiveHooks)
        }
        foreach ($hookIssue in $hookIssues) {
            if ([string]$hookIssue.Message -match '^Unknown hook stage') { continue }
            $issues.Add([pscustomobject]@{
                    Severity = [string]$hookIssue.Severity
                    Path = if ($hookIssue.Path) { "hooks.$($hookIssue.Stage).$($hookIssue.Path)" } else { "hooks.$($hookIssue.Stage)" }
                    Message = [string]$hookIssue.Message
                })
        }
    }
    return @($issues.ToArray())
}

function Get-SetupDeploymentOrderSummary {
    <#
    .SYNOPSIS
        Summarizes configured item dependency overrides and named hook steps.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][pscustomobject]$WizardState, [Parameter()][AllowNull()][pscustomobject]$AssetsAndHooks = $null)
    $targets = @(Get-SetupDeploymentOrderTargetFromWizardState -WizardState $WizardState)
    $customItems = @($targets | Where-Object { $_.HasExplicitDependencies })
    $effectiveHooks = if ($null -ne $AssetsAndHooks) { $AssetsAndHooks } else { Get-OptionalObjectPropertyValue -InputObject $WizardState -PropertyName 'AssetsAndHooks' }
    $stepCount = @(Get-SetupDeploymentOrderNamedHookEntry -AssetsAndHooks $effectiveHooks).Count
    if ($customItems.Count -eq 0 -and $stepCount -eq 0) { return 'Default deployment order' }
    $parts = [System.Collections.Generic.List[string]]::new()
    if ($customItems.Count -gt 0) { $parts.Add("$($customItems.Count) item dependency override(s)") }
    if ($stepCount -gt 0) { $parts.Add("$stepCount named hook step(s)") }
    return ($parts -join ', ')
}

function Get-SetupDeploymentOrderWarning {
    <#
    .SYNOPSIS
        Returns the setup-map warning for unresolved deployment ordering errors.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][pscustomobject]$WizardState,
        [Parameter()][string]$RepositoryRoot = '',
        [Parameter()][AllowEmptyCollection()][string[]]$Assets = @(),
        [Parameter()][AllowEmptyCollection()][string[]]$DataPath = @(),
        [Parameter()][AllowNull()][pscustomobject]$AssetsAndHooks = $null
    )
    $errors = @(Get-SetupDeploymentOrderIssue -WizardState $WizardState -RepositoryRoot $RepositoryRoot -Assets $Assets -DataPath $DataPath -AssetsAndHooks $AssetsAndHooks | Where-Object { $_.Severity -eq 'Error' })
    if ($errors.Count -eq 0) { return '' }
    return "Fix $($errors.Count) deployment order issue(s) before applying: $($errors[0].Message)"
}

function Set-SetupDeploymentOrderEntryDependsOn {
    <#
    .SYNOPSIS
        Sets or removes dependsOn on one mutable item entry.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Mutates copied in-memory editor state only; repository writes happen through Preview and Apply.')]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseOutputTypeCorrectly', '', Justification = 'Returns an updated copied entry that may be a string, ordered dictionary or hashtable.')]
    [CmdletBinding()]
    [OutputType([object])]
    param(
        [Parameter()][AllowNull()][object]$Entry,
        [Parameter()][AllowEmptyCollection()][string[]]$DependsOn = @(),
        [Parameter(Mandatory)][string]$Id,
        [Parameter()][switch]$ExplicitEmpty
    )
    if ($Entry -is [string]) {
        if ($DependsOn.Count -eq 0 -and -not $ExplicitEmpty) { return $Entry }
        $copy = [ordered]@{}
        if ($Id -match '^(?i)data:') { $copy['tableName'] = $Entry }
        elseif ($Id -match '^(?i)cmrApp:') { $copy['key'] = $Entry }
        else { $copy['path'] = $Entry }
        $copy['dependsOn'] = @($DependsOn)
        return $copy
    }
    if ($Entry -is [System.Collections.IDictionary]) {
        if ($DependsOn.Count -gt 0) { $Entry['dependsOn'] = @($DependsOn) }
        elseif ($ExplicitEmpty) { $Entry['dependsOn'] = @() }
        elseif ($Entry.Contains('dependsOn')) { $Entry.Remove('dependsOn') }
    }
    return $Entry
}

function Set-SetupDeploymentOrderTargetDependencies {
    <#
    .SYNOPSIS
        Updates one target's dependsOn in copied wizard-state sections.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Mutates copied in-memory editor state only; repository writes happen through Preview and Apply.')]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Updates all dependency edges for one target entry.')]
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory)][pscustomobject]$WorkingState,
        [Parameter(Mandatory)][pscustomobject]$Target,
        [Parameter()][AllowEmptyCollection()][string[]]$DependsOn = @(),
        [Parameter()][switch]$ExplicitEmpty
    )
    $normalized = @($DependsOn | ForEach-Object { ConvertTo-SetupDeploymentStepReference -Reference ([string]$_) } | Where-Object { $_ })
    switch ($Target.Section) {
        'Data' {
            $list = [System.Collections.Generic.List[object]]::new()
            foreach ($entry in @($WorkingState.DataEntries)) { $list.Add($entry) }
            if ($Target.Index -lt 0 -or $Target.Index -ge $list.Count) { return $false }
            $list[$Target.Index] = Set-SetupDeploymentOrderEntryDependsOn -Entry $list[$Target.Index] -DependsOn $normalized -Id $Target.Id -ExplicitEmpty:$ExplicitEmpty
            $WorkingState.DataEntries = @($list.ToArray())
        }
        'Modules' {
            if ($null -eq $WorkingState.Modules -or $Target.Index -lt 0 -or $Target.Index -ge @($WorkingState.Modules.Modules).Count) { return $false }
            $entries = @($WorkingState.Modules.Modules)
            $entries[$Target.Index] = Set-SetupDeploymentOrderEntryDependsOn -Entry $entries[$Target.Index] -DependsOn $normalized -Id $Target.Id -ExplicitEmpty:$ExplicitEmpty
            $WorkingState.Modules.Modules = @($entries)
        }
        'SharePointPnp' {
            if ($null -eq $WorkingState.SharePointPnp -or $Target.Index -lt 0 -or $Target.Index -ge @($WorkingState.SharePointPnp.Sets).Count) { return $false }
            $entries = @($WorkingState.SharePointPnp.Sets)
            $entries[$Target.Index] = Set-SetupDeploymentOrderEntryDependsOn -Entry $entries[$Target.Index] -DependsOn $normalized -Id $Target.Id -ExplicitEmpty:$ExplicitEmpty
            $WorkingState.SharePointPnp.Sets = @($entries)
        }
        'ClassicPowerPagesSites' {
            $entries = @($WorkingState.ClassicPowerPagesSites)
            if ($Target.Index -lt 0 -or $Target.Index -ge $entries.Count) { return $false }
            $entries[$Target.Index] = Set-SetupDeploymentOrderEntryDependsOn -Entry $entries[$Target.Index] -DependsOn $normalized -Id $Target.Id -ExplicitEmpty:$ExplicitEmpty
            $WorkingState.ClassicPowerPagesSites = @($entries)
        }
        'CodeSite' {
            $solutions = @(Get-SetupDeploymentOrderWizardStateSolutions -WizardState $WorkingState)
            if ($Target.SolutionIndex -lt 0 -or $Target.SolutionIndex -ge $solutions.Count) { return $false }
            $solution = $solutions[$Target.SolutionIndex]
            if ($solution -isnot [System.Collections.IDictionary]) { return $false }
            $codeSites = @($solution['codeSites'])
            if ($Target.CodeSiteIndex -lt 0 -or $Target.CodeSiteIndex -ge $codeSites.Count) { return $false }
            $codeSites[$Target.CodeSiteIndex] = Set-SetupDeploymentOrderEntryDependsOn -Entry $codeSites[$Target.CodeSiteIndex] -DependsOn $normalized -Id $Target.Id -ExplicitEmpty:$ExplicitEmpty
            $solution['codeSites'] = @($codeSites)
        }
        'CmrApp' {
            $entries = @($WorkingState.CmrApps)
            if ($Target.Index -lt 0 -or $Target.Index -ge $entries.Count) { return $false }
            $entries[$Target.Index] = Set-SetupDeploymentOrderEntryDependsOn -Entry $entries[$Target.Index] -DependsOn $normalized -Id $Target.Id -ExplicitEmpty:$ExplicitEmpty
            $WorkingState.CmrApps = @($entries)
        }
        default { return $false }
    }
    return $true
}

function Copy-SetupDeploymentOrderWizardState {
    <#
    .SYNOPSIS
        Copies the wizard-state sections edited by the deployment order screen.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param([Parameter(Mandatory)][pscustomobject]$WizardState)
    $settings = [ordered]@{}
    $sourceSettings = Get-OptionalObjectPropertyValue -InputObject $WizardState -PropertyName 'ConfigurationSettings'
    if ($sourceSettings -is [System.Collections.IDictionary]) {
        foreach ($key in $sourceSettings.Keys) { $settings[[string]$key] = Copy-SetupDeploymentOrderValue -Value $sourceSettings[$key] }
    }
    $modules = [pscustomobject]@{
        Modules = Copy-SetupDeploymentOrderValue -Value @((Get-OptionalObjectPropertyValue -InputObject (Get-OptionalObjectPropertyValue -InputObject $WizardState -PropertyName 'Modules') -PropertyName 'Modules'))
        ShapeError = [string](Get-OptionalObjectPropertyValue -InputObject (Get-OptionalObjectPropertyValue -InputObject $WizardState -PropertyName 'Modules') -PropertyName 'ShapeError')
    }
    $pnpSource = Get-OptionalObjectPropertyValue -InputObject $WizardState -PropertyName 'SharePointPnp'
    $pnp = [pscustomobject]@{
        SiteUrlEnvironmentVariable = [string](Get-OptionalObjectPropertyValue -InputObject $pnpSource -PropertyName 'SiteUrlEnvironmentVariable')
        Sets = Copy-SetupDeploymentOrderValue -Value @((Get-OptionalObjectPropertyValue -InputObject $pnpSource -PropertyName 'Sets'))
    }
    $solutionSource = Get-OptionalObjectPropertyValue -InputObject $WizardState -PropertyName 'SolutionData'
    $solutionField = 'SolutionData'
    if ($null -eq $solutionSource) { $solutionSource = Get-OptionalObjectPropertyValue -InputObject $WizardState -PropertyName 'SolutionResult'; $solutionField = 'SolutionResult' }
    $solutionCopy = $null
    if ($null -ne $solutionSource) {
        $solutionCopy = [pscustomobject]@{
            Solutions = Copy-SetupDeploymentOrderValue -Value @((Get-OptionalObjectPropertyValue -InputObject $solutionSource -PropertyName 'Solutions'))
        }
    }
    $hooks = Get-SetupDeploymentAssetAndHookConfiguration -Config @{
        assets = @(Get-OptionalObjectPropertyValue -InputObject (Get-OptionalObjectPropertyValue -InputObject $WizardState -PropertyName 'AssetsAndHooks') -PropertyName 'Assets')
        hooks  = Get-OptionalObjectPropertyValue -InputObject (Get-OptionalObjectPropertyValue -InputObject $WizardState -PropertyName 'AssetsAndHooks') -PropertyName 'Hooks'
    }
    $copy = [pscustomobject]@{
        DataEntries = Copy-SetupDeploymentOrderValue -Value @((Get-OptionalObjectPropertyValue -InputObject $WizardState -PropertyName 'DataEntries'))
        CmrApps = Copy-SetupDeploymentOrderValue -Value @(Get-SetupDeploymentOrderCmrApps -WizardState $WizardState)
        Modules = $modules
        SharePointPnp = $pnp
        ClassicPowerPagesSites = Copy-SetupDeploymentOrderValue -Value @((Get-OptionalObjectPropertyValue -InputObject $WizardState -PropertyName 'ClassicPowerPagesSites'))
        ConfigurationSettings = $settings
        AssetsAndHooks = $hooks
        RepositoryRoot = [string](Get-OptionalObjectPropertyValue -InputObject $WizardState -PropertyName 'RepositoryRoot')
        SolutionField = $solutionField
    }
    if ($null -ne $solutionCopy) {
        $copy | Add-Member -NotePropertyName $solutionField -NotePropertyValue $solutionCopy
    }
    return $copy
}

function ConvertTo-SetupDeploymentOrderComparable {
    <#
    .SYNOPSIS
        Produces a stable literal for comparing wizard-state sections.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter()][AllowNull()][object]$Value)
    return ConvertTo-SetupPowerShellDataLiteral -Value (Copy-SetupDeploymentOrderValue -Value $Value)
}

function Save-SetupDeploymentOrderWorkingState {
    <#
    .SYNOPSIS
        Commits edited item dependencies back to wizard state and flags changed sections.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param([Parameter(Mandatory)][pscustomobject]$WizardState, [Parameter(Mandatory)][pscustomobject]$WorkingState)
    $changed = $false
    if ((ConvertTo-SetupDeploymentOrderComparable -Value @($WizardState.DataEntries)) -ne (ConvertTo-SetupDeploymentOrderComparable -Value @($WorkingState.DataEntries))) {
        $WizardState.DataEntries = @($WorkingState.DataEntries)
        $WizardState.DataEntriesChanged = $true
        $changed = $true
    }
    if ((ConvertTo-SetupDeploymentOrderComparable -Value @($WizardState.Modules.Modules)) -ne (ConvertTo-SetupDeploymentOrderComparable -Value @($WorkingState.Modules.Modules))) {
        $WizardState.Modules.Modules = @($WorkingState.Modules.Modules)
        $WizardState.ModulesChanged = $true
        $changed = $true
    }
    if ((ConvertTo-SetupDeploymentOrderComparable -Value @($WizardState.SharePointPnp.Sets)) -ne (ConvertTo-SetupDeploymentOrderComparable -Value @($WorkingState.SharePointPnp.Sets))) {
        $WizardState.SharePointPnp.Sets = @($WorkingState.SharePointPnp.Sets)
        $WizardState.SharePointPnpChanged = $true
        if ($WizardState.ConfigurationSettings -is [System.Collections.IDictionary]) {
            $WizardState.ConfigurationSettings['sharepointpnp'] = ConvertTo-SetupSharePointPnpData -Configuration $WizardState.SharePointPnp
        }
        $changed = $true
    }
    if ((ConvertTo-SetupDeploymentOrderComparable -Value @($WizardState.ClassicPowerPagesSites)) -ne (ConvertTo-SetupDeploymentOrderComparable -Value @($WorkingState.ClassicPowerPagesSites))) {
        $WizardState.ClassicPowerPagesSites = @($WorkingState.ClassicPowerPagesSites)
        $WizardState.ClassicPowerPagesSitesChanged = $true
        $changed = $true
    }
    $solutionSource = Get-OptionalObjectPropertyValue -InputObject $WizardState -PropertyName 'SolutionData'
    if ($null -eq $solutionSource) { $solutionSource = Get-OptionalObjectPropertyValue -InputObject $WizardState -PropertyName 'SolutionResult' }
    $workingSolutions = if ($null -ne $solutionSource) { Get-SetupDeploymentOrderWizardStateSolutions -WizardState $WorkingState } else { @() }
    if ($null -ne $solutionSource -and (ConvertTo-SetupDeploymentOrderComparable -Value @($solutionSource.Solutions)) -ne (ConvertTo-SetupDeploymentOrderComparable -Value @($workingSolutions))) {
        $solutionSource.Solutions = @($workingSolutions)
        $changed = $true
    }
    $workingCmr = @($WorkingState.CmrApps)
    $currentCmr = @(Get-SetupDeploymentOrderCmrApps -WizardState $WizardState)
    if ((ConvertTo-SetupDeploymentOrderComparable -Value $currentCmr) -ne (ConvertTo-SetupDeploymentOrderComparable -Value $workingCmr)) {
        $cmrState = Get-OptionalObjectPropertyValue -InputObject $WizardState -PropertyName 'Cmr'
        if ($null -ne $cmrState) {
            $cmrState.Apps = @($workingCmr)
            $WizardState.CmrChanged = $true
            if ($WizardState.ConfigurationSettings -is [System.Collections.IDictionary]) {
                Set-SetupCmrConfigurationSetting -Settings $WizardState.ConfigurationSettings -Configuration $cmrState
            }
        }
        else {
            $WizardState.CmrApps = @($workingCmr)
            if ($WizardState.ConfigurationSettings -is [System.Collections.IDictionary]) {
                $WizardState.ConfigurationSettings['cmrApps'] = @($workingCmr)
            }
        }
        $changed = $true
    }
    return $changed
}

function Read-SetupDeploymentOrderNamedHookStep {
    <#
    .SYNOPSIS
        Reads one named hook step entry through setup prompts.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter()][AllowNull()][System.Collections.IDictionary]$ExistingEntry,
        [Parameter()][string]$CurrentStage = '',
        [Parameter()][AllowNull()][object]$InitialTarget,
        [Parameter()][string]$RepositoryRoot = '',
        [Parameter()][AllowEmptyCollection()][string[]]$OtherStepNames = @(),
        [Parameter()][string]$HelpDocRelativePath,
        [Parameter()][string]$HelpRef
    )
    $step = if ($ExistingEntry) { Copy-SetupDeploymentOrderValue -Value $ExistingEntry } else { [ordered]@{} }
    $initialStage = [string](Get-OptionalObjectPropertyValue -InputObject $InitialTarget -PropertyName 'Stage')
    if ([string]::IsNullOrWhiteSpace($initialStage)) { $initialStage = $CurrentStage }
    $initialName = [string](Get-OptionalObjectPropertyValue -InputObject $InitialTarget -PropertyName 'Name')
    if ($initialName) { $step['name'] = $initialName }
    while ($true) {
        $name = Read-TextWithDefault -Prompt 'Named hook step name' -DefaultValue ([string]$step['name']) `
            -PromptGuidanceLines @('Use a unique name containing letters, digits, underscores, dots or hyphens.') `
            -PromptGuidanceDocRelativePath $HelpDocRelativePath -PromptGuidanceRef $HelpRef
        if ($null -eq $name) { return $null }
        $name = $name.Trim()
        if ($name -notmatch '^[A-Za-z0-9][A-Za-z0-9_.-]*$') { Write-Host 'Enter a name that starts with a letter or digit and contains only letters, digits, "_", "." and "-".' -ForegroundColor Yellow; continue }
        if ($name -in $OtherStepNames) { Write-Host "A named hook step named '$name' already exists." -ForegroundColor Yellow; continue }
        $step['name'] = $name
        break
    }
    while ($true) {
        $script = Read-TextWithDefault -Prompt 'Named hook script path (repository-relative or [alm]/...)' -DefaultValue ([string]$step['script']) `
            -PromptGuidanceLines @('The script must also be packaged in assets or a data folder.', 'The script runs with pipeline credentials; review it before applying.') `
            -PromptGuidanceDocRelativePath $HelpDocRelativePath -PromptGuidanceRef $HelpRef
        if ($null -eq $script) { return $null }
        $normalized = $script.Trim().Replace('\', '/')
        $pathError = Get-SetupDeploymentRepositoryPathError -Path $normalized -AllowAlmPlaceholder
        if ($pathError) { Write-Host $pathError -ForegroundColor Yellow; continue }
        if (-not $normalized.StartsWith('[alm]/', [System.StringComparison]::OrdinalIgnoreCase) -and
            $RepositoryRoot -and -not (Test-Path -LiteralPath (Join-Path $RepositoryRoot $normalized) -PathType Leaf)) {
            Write-Host "Script '$normalized' was not found in the repository." -ForegroundColor Yellow; continue
        }
        $step['script'] = $normalized
        break
    }
    $stageChoices = @(Get-SetupDeploymentHookStageName)
    $defaultStageIndex = 0
    for ($index = 0; $index -lt $stageChoices.Count; $index++) {
        if ($stageChoices[$index] -ieq $initialStage -or $stageChoices[$index] -ieq [string]$step['stage']) { $defaultStageIndex = $index; break }
    }
    $orderedChoices = @($stageChoices[$defaultStageIndex]) + @(for ($index = 0; $index -lt $stageChoices.Count; $index++) { if ($index -ne $defaultStageIndex) { $stageChoices[$index] } })
    $selection = Select-FromMenu -Title 'Which hook stage should this named step run in?' -Items $orderedChoices `
        -PromptGuidanceLines @('Named hook steps run alongside legacy hook path entries according to dependency and listing order in their stage.', 'The script receives HookType set to the stage name and StepName set to the entry name.') `
        -PromptGuidanceDocRelativePath $HelpDocRelativePath -PromptGuidanceRef $HelpRef
    if ($null -eq $selection) { return $null }
    $stage = $orderedChoices[$selection]
    $hasExplicitDependencies = $step.Contains('dependsOn') -and $null -ne $step['dependsOn']
    $currentDependencies = @()
    if ($hasExplicitDependencies) {
        $rawDependencies = $step['dependsOn']
        if ($rawDependencies -is [string]) { $rawDependencies = @($rawDependencies) }
        $currentDependencies = @($rawDependencies | ForEach-Object { [string]$_ })
    }
    # Use 'none' for an explicit empty dependency list so pressing Enter on an
    # existing independent step preserves its behavior; 'default' removes the
    # property because blank input returns the non-empty default value here.
    $defaultDependencyText = if (-not $hasExplicitDependencies) {
        ''
    }
    elseif ($currentDependencies.Count -gt 0) {
        $currentDependencies -join ', '
    }
    else {
        'none'
    }
    while ($true) {
        $dependencyText = Read-TextWithDefault -Prompt "Steps that must run first (comma-separated IDs; type 'none' for no dependencies; type 'default' to remove dependencies)" -DefaultValue $defaultDependencyText -AllowEmpty `
            -PromptGuidanceLines @('Use data:<name>, module:<path>, sharepoint:<name>, codeSite:<path>, classicSite:<name>, cmrApp:<key>, hook:<name>, solution:<name>, solution:*, phase:<name> or a collection wildcard such as data:*.', "Type 'none' to record an explicit empty dependency list, or 'default' to remove dependsOn and use default ordering.") `
            -PromptGuidanceDocRelativePath $HelpDocRelativePath -PromptGuidanceRef $HelpRef
        if ($null -eq $dependencyText) { return $null }
        if ($dependencyText.Trim() -ieq 'none') {
            $step['dependsOn'] = @()
            return [pscustomobject]@{ Stage = $stage; Entry = $step }
        }
        if ($dependencyText.Trim() -ieq 'default') {
            if ($step.Contains('dependsOn')) { $step.Remove('dependsOn') }
            return [pscustomobject]@{ Stage = $stage; Entry = $step }
        }
        $dependencies = @($dependencyText -split ',' | ForEach-Object { $_.Trim() } | Where-Object { $_ })
        if (@($dependencies | Where-Object { $_ -ieq $name }).Count -gt 0) { Write-Host 'A named hook step cannot depend on itself.' -ForegroundColor Yellow; continue }
        if ($dependencies.Count -gt 0) { $step['dependsOn'] = @($dependencies | Select-Object -Unique) }
        elseif ($step.Contains('dependsOn')) { $step.Remove('dependsOn') }
        return [pscustomobject]@{ Stage = $stage; Entry = $step }
    }
}

function Set-SetupDeploymentOrderNamedHookEntry {
    <#
    .SYNOPSIS
        Adds, replaces or moves one named hook entry in an AssetsAndHooks configuration.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Mutates copied in-memory editor state only; repository writes happen through Preview and Apply.')]
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory)][pscustomobject]$AssetsAndHooks,
        [Parameter(Mandatory)][System.Collections.IDictionary]$Entry,
        [Parameter(Mandatory)][string]$Stage,
        [Parameter()][int]$ReplaceIndex = -1,
        [Parameter()][string]$ReplaceStage = ''
    )
    if ($ReplaceIndex -ge 0 -and -not [string]::IsNullOrWhiteSpace($ReplaceStage)) {
        if (-not $AssetsAndHooks.Hooks.Contains($ReplaceStage)) { return $false }
        $existing = @($AssetsAndHooks.Hooks[$ReplaceStage])
        if ($ReplaceIndex -ge $existing.Count) { return $false }
        if ($ReplaceStage -ieq $Stage) {
            $existing[$ReplaceIndex] = $Entry
            $AssetsAndHooks.Hooks[$ReplaceStage] = @($existing)
            return $true
        }
        $remaining = @(for ($i = 0; $i -lt $existing.Count; $i++) { if ($i -ne $ReplaceIndex) { $existing[$i] } })
        if ($remaining.Count -gt 0) { $AssetsAndHooks.Hooks[$ReplaceStage] = $remaining } else { $AssetsAndHooks.Hooks.Remove($ReplaceStage) }
    }
    $targetEntries = if ($AssetsAndHooks.Hooks.Contains($Stage)) { @($AssetsAndHooks.Hooks[$Stage]) } else { @() }
    $AssetsAndHooks.Hooks[$Stage] = @($targetEntries) + @($Entry)
    return $true
}

function Remove-SetupDeploymentOrderNamedHookEntry {
    <#
    .SYNOPSIS
        Removes one named hook entry by stage and index.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Mutates copied in-memory editor state only; repository writes happen through Preview and Apply.')]
    [CmdletBinding()]
    [OutputType([bool])]
    param([Parameter(Mandatory)][pscustomobject]$AssetsAndHooks, [Parameter(Mandatory)][string]$Stage, [Parameter(Mandatory)][int]$Index)
    if (-not $AssetsAndHooks.Hooks.Contains($Stage)) { return $false }
    $entries = @($AssetsAndHooks.Hooks[$Stage])
    if ($Index -lt 0 -or $Index -ge $entries.Count) { return $false }
    $remaining = @(for ($i = 0; $i -lt $entries.Count; $i++) { if ($i -ne $Index) { $entries[$i] } })
    if ($remaining.Count -gt 0) { $AssetsAndHooks.Hooks[$Stage] = $remaining } else { $AssetsAndHooks.Hooks.Remove($Stage) }
    return $true
}

function Invoke-SetupDeploymentOrderEditor {
    <#
    .SYNOPSIS
        Edits item dependsOn values and named hook steps under Advanced in guided setup.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][pscustomobject]$WizardState,
        [Parameter()][string]$RepositoryRoot = '',
        [Parameter()][AllowEmptyCollection()][string[]]$DataPath = @(),
        [Parameter(Mandatory)][string]$HelpDocRelativePath,
        [Parameter(Mandatory)][string]$HelpRef
    )
    $working = Copy-SetupDeploymentOrderWizardState -WizardState $WizardState
    $originalHooks = Get-SetupDeploymentAssetAndHookConfiguration -Config @{
        assets = @($WizardState.AssetsAndHooks.Assets); hooks = $WizardState.AssetsAndHooks.Hooks
    }
    $originalTargetsText = ConvertTo-SetupDeploymentOrderComparable -Value @{
        data = @($WizardState.DataEntries); modules = @($WizardState.Modules.Modules); sharepoint = @($WizardState.SharePointPnp.Sets)
        classic = @($WizardState.ClassicPowerPagesSites); solutions = @((Get-SetupDeploymentOrderWizardStateSolutions -WizardState $WizardState))
        cmr = @(Get-SetupDeploymentOrderCmrApps -WizardState $WizardState)
    }
    while ($true) {
        $targets = @(Get-SetupDeploymentOrderTargetFromWizardState -WizardState $working)
        $solutions = @(Get-SetupDeploymentOrderWizardStateSolutions -WizardState $working | ForEach-Object { [string](Get-OptionalObjectPropertyValue -InputObject $_ -PropertyName 'name') } | Where-Object { $_ })
        $issues = @(Get-SetupDeploymentOrderIssue -WizardState $working -RepositoryRoot $RepositoryRoot -Assets @($working.AssetsAndHooks.Assets) -DataPath $DataPath)
        $planRows = @(Get-SetupDeploymentOrderPlan -Targets $targets -AssetsAndHooks $working.AssetsAndHooks -Solutions $solutions)
        $namedHooks = @(Get-SetupDeploymentOrderNamedHookEntry -AssetsAndHooks $working.AssetsAndHooks)
        Write-Section -Message 'Configure deployment order' -GuidanceLines @(
            'Dependencies move configured items and order hook steps without changing the fixed deployment safety spine.',
            'Select an item or named hook step to edit its dependsOn references. The effective plan is read-only.',
            'Item and phase references include data:<name>, module:<path>, sharepoint:<name>, codeSite:<path>, classicSite:<name>, cmrApp:<key>, hook:<name>, solution:<name>, solution:*, phase:<name> and collection wildcards such as data:*.'
        ) -GuidanceDocRelativePath $HelpDocRelativePath -GuidanceRef $HelpRef
        foreach ($issue in $issues) {
            Write-Host "$($issue.Severity) ($($issue.Path)): $($issue.Message)" -ForegroundColor $(if ($issue.Severity -eq 'Error') { 'Red' } else { 'Yellow' })
        }
        $items = [System.Collections.Generic.List[string]]::new()
        $actions = [System.Collections.Generic.List[object]]::new()
        $sections = [System.Collections.Generic.List[object]]::new()
        $planRowsTable = [System.Collections.Generic.List[object]]::new()
        $planStart = $items.Count
        $idx = 0
        foreach ($row in $planRows) {
            $idx++
            $items.Add("Plan: $($row.Step) [$($row.RunsAt)]")
            $actions.Add([pscustomobject]@{ Kind = 'PlanRow' })
            $planRowsTable.Add([pscustomobject]@{ Cells = @([string]$idx, $row.Step, $row.Type, $row.RunsAt, $row.Position, $row.WaitsFor) })
        }
        if ($planRowsTable.Count -gt 0) {
            $sections.Add([pscustomobject]@{ Title = 'Effective deployment plan'; StartIndex = $planStart; ItemCount = $planRowsTable.Count; Columns = @('#', 'Step', 'Type', 'Runs at', 'Position', 'Waits for'); Rows = $planRowsTable.ToArray() })
        }
        $targetStart = $items.Count
        $targetRows = [System.Collections.Generic.List[object]]::new()
        foreach ($target in $targets) {
            $position = if ($target.HasExplicitDependencies) { 'Custom' } else { 'Default' }
            $targetDependsText = if (-not $target.HasExplicitDependencies) {
                'default'
            }
            elseif (@($target.DependsOn).Count -gt 0) {
                @($target.DependsOn) -join ', '
            }
            else {
                '(none)'
            }
            $items.Add("$($target.Label)")
            $actions.Add([pscustomobject]@{ Kind = 'Target'; Target = $target })
            $targetRows.Add([pscustomobject]@{ Cells = @($target.Label, $target.Id, $targetDependsText, $position); Actions = @() })
        }
        if ($targetRows.Count -gt 0) {
            $sections.Add([pscustomobject]@{ Title = 'Configured items'; StartIndex = $targetStart; ItemCount = $targetRows.Count; Columns = @('Item', 'Step ID', 'Depends on', 'Position'); Rows = $targetRows.ToArray() })
        }
        $stepStart = $items.Count
        $stepRows = [System.Collections.Generic.List[object]]::new()
        foreach ($hook in $namedHooks) {
            $items.Add("Hook step: $($hook.Name) at $($hook.Stage)")
            $actions.Add([pscustomobject]@{ Kind = 'HookStep'; Hook = $hook })
            $stepRows.Add([pscustomobject]@{ Cells = @($hook.Name, $hook.Script, $hook.Stage, (@($hook.DependsOn) -join ', ')); Actions = @([pscustomobject]@{ Name = 'Remove' }) })
        }
        if ($stepRows.Count -gt 0) {
            $sections.Add([pscustomobject]@{ Title = 'Named hook steps'; StartIndex = $stepStart; ItemCount = $stepRows.Count; Columns = @('Name', 'Script', 'Hook stage', 'Waits for'); Rows = $stepRows.ToArray() })
        }
        $moreStart = $items.Count
        $items.Add('Add named hook step'); $actions.Add([pscustomobject]@{ Kind = 'AddStep' })
        $items.Add('Clear all item dependencies'); $actions.Add([pscustomobject]@{ Kind = 'ClearDependencies' })
        $items.Add('Done'); $actions.Add([pscustomobject]@{ Kind = 'Done' })
        $sections.Add([pscustomobject]@{ Title = 'More options'; StartIndex = $moreStart; ItemCount = $items.Count - $moreStart; IsAction = $true })
        $selection = Select-FromMenu -Title "Configure deployment order - $(Get-SetupDeploymentOrderSummary -WizardState $working -AssetsAndHooks $working.AssetsAndHooks)" `
            -Items $items.ToArray() -MenuSections $sections.ToArray() -PreserveExistingContent -SkipPromptGuidance
        if ($null -eq $selection) { return $null }
        $rowAction = Get-SetupMenuRowAction -Selection $selection
        if ($null -ne $rowAction) {
            $selectedAction = $actions[$rowAction.Index]
            if ($selectedAction.Kind -eq 'Target' -and $rowAction.Action -eq 'Remove') {
                [void](Set-SetupDeploymentOrderTargetDependencies -WorkingState $working -Target $selectedAction.Target -DependsOn @())
                continue
            }
            if ($selectedAction.Kind -eq 'HookStep' -and $rowAction.Action -eq 'Remove') {
                $hook = $selectedAction.Hook
                if (Read-YesNo -Prompt "Remove named hook step '$($hook.Name)' from stage '$($hook.Stage)'?" -DefaultNo) {
                    $null = Remove-SetupDeploymentOrderNamedHookEntry -AssetsAndHooks $working.AssetsAndHooks -Stage $hook.Stage -Index $hook.Index
                }
                continue
            }
            throw 'A deployment order table action did not target a supported row.'
        }
        $action = $actions[$selection]
        switch ($action.Kind) {
            'PlanRow' { Write-Host 'The effective plan is read-only. Select a configured item or named hook step to change dependencies.' -ForegroundColor Yellow }
            'Target' {
                $target = $action.Target
                $defaultText = if (-not $target.HasExplicitDependencies) {
                    ''
                }
                elseif (@($target.DependsOn).Count -gt 0) {
                    @($target.DependsOn) -join ', '
                }
                else {
                    'none'
                }
                while ($true) {
                    $text = Read-TextWithDefault -Prompt "Depends on for '$($target.Label)' (comma-separated IDs; type 'none' for no dependencies; type 'default' to restore default)" `
                        -DefaultValue $defaultText -AllowEmpty `
                        -PromptGuidanceLines @('Use phase:<name>, data:<name>, module:<path>, sharepoint:<name>, codeSite:<path>, classicSite:<name>, cmrApp:<key>, hook:<name>, solution:<name>, solution:*, or collection wildcards such as data:*.', "Type 'none' to record an explicit empty dependency list, or 'default' to remove dependsOn and restore default placement.") `
                        -PromptGuidanceDocRelativePath $HelpDocRelativePath -PromptGuidanceRef $HelpRef
                    if ($null -eq $text) { break }
                    if ($text.Trim() -ieq 'none') { [void](Set-SetupDeploymentOrderTargetDependencies -WorkingState $working -Target $target -DependsOn @() -ExplicitEmpty); break }
                    if ($text.Trim() -ieq 'default') { [void](Set-SetupDeploymentOrderTargetDependencies -WorkingState $working -Target $target -DependsOn @()); break }
                    if ([string]::IsNullOrWhiteSpace($text)) { [void](Set-SetupDeploymentOrderTargetDependencies -WorkingState $working -Target $target -DependsOn @()); break }
                    $deps = @($text -split ',' | ForEach-Object { $_.Trim() } | Where-Object { $_ })
                    [void](Set-SetupDeploymentOrderTargetDependencies -WorkingState $working -Target $target -DependsOn $deps)
                    break
                }
            }
            'HookStep' {
                $hook = $action.Hook
                $otherNames = @($namedHooks | Where-Object { $_.Name -and $_.Name -ine $hook.Name } | ForEach-Object { $_.Name })
                $updated = Read-SetupDeploymentOrderNamedHookStep -ExistingEntry $hook.Entry -CurrentStage $hook.Stage -RepositoryRoot $RepositoryRoot -OtherStepNames $otherNames -HelpDocRelativePath $HelpDocRelativePath -HelpRef $HelpRef
                if ($null -ne $updated) {
                    [void](Set-SetupDeploymentOrderNamedHookEntry -AssetsAndHooks $working.AssetsAndHooks -Entry $updated.Entry -Stage $updated.Stage -ReplaceIndex $hook.Index -ReplaceStage $hook.Stage)
                }
            }
            'AddStep' {
                $otherNames = @($namedHooks | ForEach-Object { $_.Name } | Where-Object { $_ })
                $newStep = Read-SetupDeploymentOrderNamedHookStep -RepositoryRoot $RepositoryRoot -OtherStepNames $otherNames -InitialTarget ([pscustomobject]@{ Stage = 'postDeploy' }) -HelpDocRelativePath $HelpDocRelativePath -HelpRef $HelpRef
                if ($null -ne $newStep) {
                    [void](Set-SetupDeploymentOrderNamedHookEntry -AssetsAndHooks $working.AssetsAndHooks -Entry $newStep.Entry -Stage $newStep.Stage)
                }
            }
            'ClearDependencies' {
                if (Read-YesNo -Prompt 'Clear all configured item dependencies and return items to defaults?' -DefaultNo) {
                    foreach ($target in $targets) { [void](Set-SetupDeploymentOrderTargetDependencies -WorkingState $working -Target $target -DependsOn @()) }
                }
            }
            'Done' {
                $finalIssues = @(Get-SetupDeploymentOrderIssue -WizardState $working -RepositoryRoot $RepositoryRoot -Assets @($working.AssetsAndHooks.Assets) -DataPath $DataPath)
                $errors = @($finalIssues | Where-Object { $_.Severity -eq 'Error' })
                if ($errors.Count -gt 0) {
                    Write-Host "Fix $($errors.Count) deployment order issue(s) before finishing: $($errors[0].Message)" -ForegroundColor Yellow
                    continue
                }
                [void](Save-SetupDeploymentOrderWorkingState -WizardState $WizardState -WorkingState $working)
                $newTargetsText = ConvertTo-SetupDeploymentOrderComparable -Value @{
                    data = @($WizardState.DataEntries); modules = @($WizardState.Modules.Modules); sharepoint = @($WizardState.SharePointPnp.Sets)
                    classic = @($WizardState.ClassicPowerPagesSites); solutions = @((Get-SetupDeploymentOrderWizardStateSolutions -WizardState $WizardState))
                    cmr = @(Get-SetupDeploymentOrderCmrApps -WizardState $WizardState)
                }
                $hookChanges = Get-SetupDeploymentAssetAndHookChange -Current $originalHooks -Proposed $working.AssetsAndHooks
                return [pscustomobject]@{
                    AssetsAndHooks = $working.AssetsAndHooks
                    Changed = ($originalTargetsText -ne $newTargetsText)
                    AssetsAndHooksChanged = [bool]$hookChanges.HasChanges
                    Issues = @($finalIssues)
                }
            }
        }
    }
}

function New-SetupDeploymentOrderWizardStep {
    <#
    .SYNOPSIS
        Creates the Advanced submenu wizard step for deployment ordering.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'WizardState', Justification = 'WizardState is captured by the returned step closures.')]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'HelpDocRelativePath', Justification = 'HelpDocRelativePath is captured by the returned step action closure.')]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'HelpRef', Justification = 'HelpRef is captured by the returned step action closure.')]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Builds an in-memory wizard step; it mutates wizard state only when its Action runs.')]
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][pscustomobject]$WizardState,
        [Parameter()][string]$HelpDocRelativePath = 'docs/setup/deployment-ordering.md',
        [Parameter()][string]$HelpRef = ''
    )
    $summaryCommand = Get-SetupCommandBinding -Name Get-SetupDeploymentOrderSummary
    $warningCommand = Get-SetupCommandBinding -Name Get-SetupDeploymentOrderWarning
    $editorCommand = Get-SetupCommandBinding -Name Invoke-SetupDeploymentOrderEditor
    $dataEntryPathCommand = Get-SetupCommandBinding -Name Get-SetupDataEntryPath
    return [pscustomobject]@{
        Name       = 'Configure deployment order'
        IsComplete = $true
        IsOptional = $true
        Summary    = {
            & $summaryCommand -WizardState $WizardState -AssetsAndHooks $WizardState.AssetsAndHooks
        }.GetNewClosure()
        Warning    = {
            $dataPaths = @($WizardState.DataEntries | Where-Object { $null -ne $_ } | ForEach-Object { & $dataEntryPathCommand -Entry $_ })
            & $warningCommand -WizardState $WizardState -RepositoryRoot ([string]$WizardState.RepositoryRoot) -Assets @($WizardState.AssetsAndHooks.Assets) -DataPath $dataPaths -AssetsAndHooks $WizardState.AssetsAndHooks
        }.GetNewClosure()
        Action     = {
            $dataPaths = @($WizardState.DataEntries | Where-Object { $null -ne $_ } | ForEach-Object { & $dataEntryPathCommand -Entry $_ })
            $result = & $editorCommand -WizardState $WizardState -RepositoryRoot ([string]$WizardState.RepositoryRoot) -DataPath $dataPaths -HelpDocRelativePath $HelpDocRelativePath -HelpRef $HelpRef
            if ($null -eq $result) { return }
            if ($null -ne $result.PSObject.Properties['AssetsAndHooks'] -and $null -ne $result.AssetsAndHooks -and $result.AssetsAndHooksChanged) {
                $WizardState.AssetsAndHooks = $result.AssetsAndHooks
                $WizardState.AssetsAndHooksChanged = $true
            }
            $WizardState.DeploymentOrderChanged = [bool]$WizardState.DeploymentOrderChanged -or [bool]$result.Changed
        }.GetNewClosure()
    }
}
