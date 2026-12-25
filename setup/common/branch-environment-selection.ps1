function Select-BuildValidationBaselineEnvironment {
    <#
    .SYNOPSIS
        Selects an @shortName deployment baseline distinct from the BUILD environment.
    .DESCRIPTION
        Deduplicates nonblank short names case-insensitively. Exclusions match either
        short name or URL ignoring case and trailing slashes, not full URL normalization.
        Returns empty for no eligible environments or an explicit no-baseline choice;
        cancelling returns to the environment-detail menu. CurrentBaselineRelease marks
        the current choice, including an empty no-baseline choice, and lists it first
        because the selection prompt has no default-index setting. This chooses a
        selector, not a release artifact.
    .PARAMETER CurrentBaselineRelease
        The configured @shortName baseline, an empty string for no baseline, or null
        when no baseline has been configured yet.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter()][array]$DeploymentEnvironments,
        [Parameter()][AllowEmptyString()][string]$ExcludedEnvironmentName = '',
        [Parameter()][AllowEmptyString()][string]$ExcludedEnvironmentUrl = '',
        [Parameter()][AllowNull()][AllowEmptyString()][string]$CurrentBaselineRelease = $null
    )

    $uniqueEnvironments = @()
    foreach ($environment in @($DeploymentEnvironments)) {
        $shortName = [string](Get-OptionalObjectPropertyValue -InputObject $environment -PropertyName 'ShortName')
        $environmentUrl = [string](Get-OptionalObjectPropertyValue -InputObject $environment -PropertyName 'Url')
        if (-not [string]::IsNullOrWhiteSpace($ExcludedEnvironmentName) -and $shortName -ieq $ExcludedEnvironmentName) {
            continue
        }
        if (-not [string]::IsNullOrWhiteSpace($ExcludedEnvironmentUrl) -and
            -not [string]::IsNullOrWhiteSpace($environmentUrl) -and
            $environmentUrl.TrimEnd('/') -ieq $ExcludedEnvironmentUrl.TrimEnd('/')) {
            continue
        }
        if ([string]::IsNullOrWhiteSpace($shortName) -or
            @($uniqueEnvironments | Where-Object { [string]$_.ShortName -ieq $shortName }).Count -gt 0) {
            continue
        }

        $uniqueEnvironments += [pscustomobject]@{
            ShortName = $shortName
            FriendlyName = [string](Get-OptionalObjectPropertyValue -InputObject $environment -PropertyName 'FriendlyName')
        }
    }

    if ($uniqueEnvironments.Count -eq 0) {
        Write-Host 'No deployment environments are configured, so no baseline environment can be selected. BUILD validation will deploy only the candidate release.' -ForegroundColor Yellow
        return ''
    }

    $environmentEntries = @($uniqueEnvironments | ForEach-Object {
        $friendlyName = if ([string]::IsNullOrWhiteSpace($_.FriendlyName)) { $_.ShortName } else { $_.FriendlyName }
        [pscustomobject]@{
            Label     = "$friendlyName ($($_.ShortName))"
            ShortName = [string]$_.ShortName
            Value     = "@$($_.ShortName)"
        }
    })

    $currentBaselineShortName = ''
    if (-not [string]::IsNullOrWhiteSpace($CurrentBaselineRelease)) {
        $currentBaselineShortName = $CurrentBaselineRelease.Trim()
        if ($currentBaselineShortName.StartsWith('@')) {
            $currentBaselineShortName = $currentBaselineShortName.Substring(1)
        }
    }

    $fixedIdentifierLabel = 'Enter a fixed BUILD run ID, build number, or release tag...'
    $entries = @()
    if ($null -ne $CurrentBaselineRelease) {
        $currentEntry = $environmentEntries | Where-Object { $_.ShortName -ieq $currentBaselineShortName } | Select-Object -First 1
        if ($currentEntry) {
            $entries += [pscustomobject]@{
                Label = "$($currentEntry.Label) (current)"
                Value = $currentEntry.Value
            }
        }
        elseif ([string]::IsNullOrWhiteSpace($currentBaselineShortName)) {
            $entries += [pscustomobject]@{
                Label = 'No baseline release (current)'
                Value = ''
            }
        }
        else {
            # A literal build identifier is a supported baseline that has no environment row.
            $entries += [pscustomobject]@{
                Label = "Fixed baseline '$CurrentBaselineRelease' (current)"
                Value = [string]$CurrentBaselineRelease
            }
        }
    }

    if (@($entries | Where-Object { [string]::IsNullOrEmpty($_.Value) }).Count -eq 0) {
        $entries += [pscustomobject]@{
            Label = 'No baseline release'
            Value = ''
        }
    }

    foreach ($environmentEntry in $environmentEntries) {
        if (@($entries | Where-Object { $_.Value -eq $environmentEntry.Value }).Count -gt 0) {
            continue
        }
        $entries += [pscustomobject]@{
            Label = $environmentEntry.Label
            Value = $environmentEntry.Value
        }
    }

    $entries += [pscustomobject]@{
        Label      = $fixedIdentifierLabel
        Value      = $null
        IsFixedNew = $true
    }

    $selectedIndex = Select-FromMenu `
        -Title 'Select the BUILD validation baseline' `
        -Items @($entries.Label) `
        -PromptGuidanceLines @(
            'A baseline deploys a previous successful BUILD before the candidate package.'
            'Choose a deployment environment to resolve its most recent successful deployment.'
            'Use a fixed BUILD run ID, build number, or release tag when a specific release must be the baseline.'
            'The baseline environment is separate from the BUILD validation target.'
        ) `
        -PromptGuidanceDocRelativePath 'docs/usage/building-releases.md#optional-baseline-release' `
        -PromptGuidanceRef (Get-Variable -Name 'ALM4DataverseRef' -Scope Script -ValueOnly -ErrorAction SilentlyContinue)
    if ($null -eq $selectedIndex) {
        Request-SetupWizardBack
    }

    $selectedEntry = $entries[$selectedIndex]
    if ($selectedEntry.PSObject.Properties.Name -contains 'IsFixedNew') {
        $currentText = if (-not [string]::IsNullOrWhiteSpace([string]$CurrentBaselineRelease) -and
            -not ([string]$CurrentBaselineRelease).TrimStart().StartsWith('@')) { [string]$CurrentBaselineRelease } else { '' }
        $fixedValue = Read-TextWithDefault `
            -Prompt 'Fixed baseline BUILD run ID, build number, or release tag' `
            -DefaultValue $currentText `
            -AllowEmpty `
            -PromptGuidanceLines @(
                'Azure DevOps accepts a numeric BUILD run ID or exact build number.'
                'GitHub accepts a BUILD run ID or the corresponding GitHub Release tag.'
                'Leave empty for no baseline release.'
            ) `
            -PromptGuidanceDocRelativePath 'docs/usage/building-releases.md#optional-baseline-release' `
            -PromptGuidanceRef (Get-Variable -Name 'ALM4DataverseRef' -Scope Script -ValueOnly -ErrorAction SilentlyContinue)
        if ($null -eq $fixedValue) {
            Request-SetupWizardBack
        }
        return $fixedValue.Trim()
    }

    return [string]$selectedEntry.Value
}

function Copy-DeploymentEnvironmentWithScheduledAnalysis {
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][object]$Environment,
        [Parameter()][bool]$ScheduledAnalysisEnabled = $false
    )

    $properties = [ordered]@{}
    if ($Environment -is [System.Collections.IDictionary]) {
        foreach ($propertyName in $Environment.Keys) {
            $properties[[string]$propertyName] = $Environment[$propertyName]
        }
    }
    else {
        foreach ($property in $Environment.PSObject.Properties) {
            $properties[[string]$property.Name] = $property.Value
        }
    }
    $properties['ScheduledAnalysisEnabled'] = $ScheduledAnalysisEnabled
    return [pscustomobject]$properties
}

function Set-DeploymentEnvironmentScheduledAnalysis {
    <#
    .SYNOPSIS
        Prompts whether each deployment environment joins scheduled COMPARE runs.
    .DESCRIPTION
        Defaults to No for new environments and the saved value for existing ones.
        Manual COMPARE runs remain available regardless of this schedule setting.
        Supports -WhatIf to skip the prompt and leave environment settings unchanged.
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    [OutputType([object[]])]
    param(
        [Parameter()][AllowEmptyCollection()][object[]]$EnvironmentConfigurations = @(),
        [Parameter()][string]$DocRelativePath = 'docs/usage/environment-analysis.md',
        [Parameter()][string]$Ref
    )

    if (-not $PSCmdlet.ShouldProcess('deployment environments', 'Configure scheduled COMPARE participation')) {
        return @($EnvironmentConfigurations)
    }

    $configuredEnvironments = [System.Collections.Generic.List[object]]::new()
    foreach ($environment in @($EnvironmentConfigurations | Where-Object { $null -ne $_ })) {
        $shortName = [string](Get-OptionalObjectPropertyValue -InputObject $environment -PropertyName 'ShortName')
        if ([string]::IsNullOrWhiteSpace($shortName)) {
            throw 'A deployment environment must have a short name before scheduled analysis can be configured.'
        }

        $promptParameters = @{
            Prompt = "Include '$shortName' in scheduled COMPARE runs?"
            PromptGuidanceLines = @(
                'Scheduled runs check this environment and fail when confirmed drift is found.'
                'Choose No to keep it out of the daily schedule; manual COMPARE runs remain available.'
                'Environment Analysis is a preview, so results could be incomplete or incorrect.'
            )
            PromptGuidanceDocRelativePath = $DocRelativePath
            PromptGuidanceRef = $Ref
        }
        if (-not [bool](Get-OptionalObjectPropertyValue -InputObject $environment -PropertyName 'ScheduledAnalysisEnabled')) {
            $promptParameters.DefaultNo = $true
        }
        $enabled = Read-YesNo @promptParameters
        if ($environment -is [System.Collections.IDictionary]) {
            $environment['ScheduledAnalysisEnabled'] = [bool]$enabled
        }
        else {
            $environment | Add-Member -NotePropertyName ScheduledAnalysisEnabled -NotePropertyValue ([bool]$enabled) -Force
        }
        $configuredEnvironments.Add($environment)
    }

    return @($configuredEnvironments.ToArray())
}

function Select-ConfiguredDeploymentEnvironment {
    <#
    .SYNOPSIS
        Interactively edits an ordered list using provider-owned environment callbacks.
    .PARAMETER AddEnvironmentScriptBlock
        Called with the current selection array as one positional argument. Returns
        an environment to append, or null to leave the list unchanged.
    .PARAMETER EditEnvironmentScriptBlock
        Optional callback receiving the current array, selected object and zero-based
        index. A non-null result replaces that entry; null retains it.
    .PARAMETER InitialEditEnvironmentName
        Opens the edit callback directly for the matching short or friendly name, then
        returns the updated list.
    .PARAMETER InitialAddEnvironment
        Runs the add callback immediately and returns the updated list without showing
        the management menu, so a deployment subitem can start the add flow.
    .DESCRIPTION
        Initial objects are retained, not deep-cloned. Move earlier and later reorder
        existing entries without reopening their detail editor, so promotion order can
        change without re-entering credentials. Done or a null management selection
        emits the current list. Callbacks own validation and side effects; exceptions,
        including wizard navigation, propagate without rollback.
    #>
    [CmdletBinding()]
    [OutputType([object[]])]
    param(
        [Parameter()][array]$InitialEnvironments,
        [Parameter(Mandatory)][scriptblock]$AddEnvironmentScriptBlock,
        [Parameter()][scriptblock]$EditEnvironmentScriptBlock,
        [Parameter()][string]$InitialEditEnvironmentName,
        [Parameter()][switch]$InitialAddEnvironment,
        [Parameter()][string]$Heading = 'Target Deployment Environments',
        [Parameter()][string]$Title = 'Manage deployment environments',
        [Parameter()][string[]]$GuidanceLines,
        [Parameter()][AllowEmptyCollection()][object[]]$Suppressions = @(),
        [Parameter()][string]$DocRelativePath,
        [Parameter()][string]$Ref
    )

    $selectedEnvironments = @()
    if ($InitialEnvironments) {
        $selectedEnvironments += @($InitialEnvironments)
    }

    $formatEnvironmentMenuLabel = {
        param($Environment)
        $shortName = [string]$Environment.ShortName
        $friendlyName = if ([string]::IsNullOrWhiteSpace($Environment.FriendlyName)) { $shortName } else { [string]$Environment.FriendlyName }
        $url = if ([string]::IsNullOrWhiteSpace($Environment.Url)) { '<not set>' } else { [string]$Environment.Url }
        "$shortName - $friendlyName ($url)"
    }.GetNewClosure()

    if ($InitialAddEnvironment) {
        $newEnvironment = & $AddEnvironmentScriptBlock @($selectedEnvironments)
        if ($null -ne $newEnvironment) {
            $selectedEnvironments += $newEnvironment
        }
        return @(Set-DeploymentEnvironmentScheduledAnalysis -EnvironmentConfigurations $selectedEnvironments -DocRelativePath $DocRelativePath -Ref $Ref)
    }

    while ($true) {
        $effectiveGuidanceLines = if ($GuidanceLines -and @($GuidanceLines).Count -gt 0) {
            @($GuidanceLines)
        }
        else {
            $defaultGuidance = @(
                'Use this step to define which environments each branch deploys to and in what order.',
                'Short names become stage labels and list order becomes promotion order, so keep both stable and intentional.'
            )
            if ($selectedEnvironments.Count -eq 0) {
                $defaultGuidance = @('No deployment environments are configured yet.') + $defaultGuidance
            }
            $defaultGuidance
        }

        Write-Section `
            -Message $Heading `
            -GuidanceLines $effectiveGuidanceLines `
            -GuidanceDocRelativePath $DocRelativePath `
            -GuidanceRef $Ref

        if (-not [string]::IsNullOrWhiteSpace($InitialEditEnvironmentName)) {
            Show-EnvironmentConfigurationTable -EnvironmentConfigurations $selectedEnvironments -Suppressions $Suppressions
            if (-not $EditEnvironmentScriptBlock) {
                throw 'An initial environment edit was requested but no edit callback is available.'
            }

            $editIndex = -1
            for ($environmentIndex = 0; $environmentIndex -lt $selectedEnvironments.Count; $environmentIndex++) {
                if ([string]$selectedEnvironments[$environmentIndex].ShortName -ieq $InitialEditEnvironmentName) {
                    $editIndex = $environmentIndex
                    break
                }
            }
            if ($editIndex -lt 0) {
                for ($environmentIndex = 0; $environmentIndex -lt $selectedEnvironments.Count; $environmentIndex++) {
                    if ([string]$selectedEnvironments[$environmentIndex].FriendlyName -ieq $InitialEditEnvironmentName) {
                        if ($editIndex -ge 0) {
                            throw "More than one deployment environment matches '$InitialEditEnvironmentName'."
                        }
                        $editIndex = $environmentIndex
                    }
                }
            }
            if ($editIndex -lt 0) {
                throw "No deployment environment matches '$InitialEditEnvironmentName'."
            }

            $savedScheduledAnalysisEnabled = [bool](Get-OptionalObjectPropertyValue -InputObject $selectedEnvironments[$editIndex] -PropertyName 'ScheduledAnalysisEnabled')
            $updatedEnvironment = & $EditEnvironmentScriptBlock @($selectedEnvironments) $selectedEnvironments[$editIndex] $editIndex
            if ($null -ne $updatedEnvironment) {
                $selectedEnvironments[$editIndex] = Copy-DeploymentEnvironmentWithScheduledAnalysis `
                    -Environment $updatedEnvironment `
                    -ScheduledAnalysisEnabled $savedScheduledAnalysisEnabled
            }
            return @(Set-DeploymentEnvironmentScheduledAnalysis -EnvironmentConfigurations $selectedEnvironments -DocRelativePath $DocRelativePath -Ref $Ref)
        }

        $menuItems = [System.Collections.Generic.List[string]]::new()
        $actions = [System.Collections.Generic.List[object]]::new()
        $menuSections = [System.Collections.Generic.List[object]]::new()
        $menuItems.Add('Add an environment')
        $actions.Add([pscustomobject]@{ Kind = 'Add' })
        $menuSections.Add([pscustomobject]@{ Title = 'Add'; StartIndex = 0; ItemCount = 1; IsAction = $true })

        $environmentStartIndex = $menuItems.Count
        $environmentRows = [System.Collections.Generic.List[object]]::new()
        for ($environmentIndex = 0; $environmentIndex -lt $selectedEnvironments.Count; $environmentIndex++) {
            $environment = $selectedEnvironments[$environmentIndex]
            $menuItems.Add((& $formatEnvironmentMenuLabel $environment))
            $actions.Add([pscustomobject]@{ Kind = 'Environment'; Index = $environmentIndex })
            $serviceAccount = [string](Get-OptionalObjectPropertyValue -InputObject $environment -PropertyName 'ServiceAccountUPN')
            $serviceAccountBusinessUnit = [string](Get-OptionalObjectPropertyValue -InputObject $environment -PropertyName 'ServiceAccountBusinessUnit')
            if ([string]::IsNullOrWhiteSpace($serviceAccountBusinessUnit)) {
                $serviceAccountBusinessUnit = 'Root (default)'
            }
            $credentials = Get-OptionalObjectPropertyValue -InputObject $environment -PropertyName 'Credentials'
            $environmentRows.Add([pscustomobject]@{
                    CanEdit = $null -ne $EditEnvironmentScriptBlock
                    Cells = @(
                        [string]$environment.ShortName
                        [string]$environment.FriendlyName
                        [string]$environment.Url
                        (Get-CredentialSummaryText -Credentials $credentials)
                        $serviceAccount
                        $serviceAccountBusinessUnit
                    )
                    Actions = @(
                        [pscustomobject]@{ Name = 'Remove' }
                        [pscustomobject]@{ Name = 'MoveUp'; Disabled = ($environmentIndex -eq 0) }
                        [pscustomobject]@{ Name = 'MoveDown'; Disabled = ($environmentIndex -eq ($selectedEnvironments.Count - 1)) }
                    )
                })
        }
        if ($environmentRows.Count -gt 0) {
            $menuSections.Add([pscustomobject]@{
                    Title      = 'Deployment environments'
                    StartIndex = $environmentStartIndex
                    ItemCount  = $environmentRows.Count
                    Columns    = @('Short name', 'Friendly name', 'Dataverse URL', 'Credential', 'Service account', 'Service account BU')
                    Rows       = $environmentRows.ToArray()
                })
        }

        $moreOptionsStartIndex = $menuItems.Count
        if ($selectedEnvironments.Count -gt 0) {
            $menuItems.Add('Clear list')
            $actions.Add([pscustomobject]@{ Kind = 'Clear' })
        }
        $menuItems.Add('Done')
        $actions.Add([pscustomobject]@{ Kind = 'Done' })
        $menuSections.Add([pscustomobject]@{
                Title      = 'More options'
                StartIndex = $moreOptionsStartIndex
                ItemCount  = $menuItems.Count - $moreOptionsStartIndex
                IsAction   = $true
            })

        $selection = Select-FromMenu `
            -Title $Title `
            -Items $menuItems.ToArray() `
            -MenuSections $menuSections.ToArray() `
            -PreserveExistingContent `
            -SkipPromptGuidance
        if ($null -eq $selection) {
            return @($selectedEnvironments)
        }

        $rowAction = Get-SetupMenuRowAction -Selection $selection
        $selectedEnvironmentIndex = -1
        $selectedEnvironmentAction = ''
        if ($null -ne $rowAction) {
            $selectedAction = $actions[$rowAction.Index]
            if ($selectedAction.Kind -ne 'Environment') {
                throw 'A deployment environment table action did not target a configured environment.'
            }
            $selectedEnvironmentIndex = [int]$selectedAction.Index
            $selectedEnvironmentAction = $rowAction.Action
        }
        else {
            $selectedAction = $actions[$selection]
            if ($selectedAction.Kind -eq 'Environment') {
                $selectedEnvironmentIndex = [int]$selectedAction.Index
                $environment = $selectedEnvironments[$selectedEnvironmentIndex]
                $recordMenuItems = @()
                if ($EditEnvironmentScriptBlock) {
                    $recordMenuItems += 'Edit environment'
                }
                if ($selectedEnvironmentIndex -gt 0) { $recordMenuItems += 'Move up' }
                if ($selectedEnvironmentIndex -lt ($selectedEnvironments.Count - 1)) { $recordMenuItems += 'Move down' }
                $recordMenuItems += @('Remove environment', 'Done')
                $recordSelection = Select-FromMenu `
                    -Title "Manage environment '$($environment.ShortName)'" `
                    -Items $recordMenuItems `
                    -ActionItems @('Done') `
                    -PromptGuidanceLines @('Edit its settings, change promotion order, or remove it from this list.')
                if ($null -eq $recordSelection) { continue }
                $selectedEnvironmentAction = switch ($recordMenuItems[$recordSelection]) {
                    'Edit environment' { 'Edit' }
                    'Move up' { 'MoveUp' }
                    'Move down' { 'MoveDown' }
                    'Remove environment' { 'Remove' }
                    default { '' }
                }
            }
        }

        if ($selectedEnvironmentIndex -ge 0) {
            switch ($selectedEnvironmentAction) {
                'Edit' {
                    if (-not $EditEnvironmentScriptBlock) { continue }
                    $savedScheduledAnalysisEnabled = [bool](Get-OptionalObjectPropertyValue -InputObject $selectedEnvironments[$selectedEnvironmentIndex] -PropertyName 'ScheduledAnalysisEnabled')
                    $updatedEnvironment = & $EditEnvironmentScriptBlock @($selectedEnvironments) $selectedEnvironments[$selectedEnvironmentIndex] $selectedEnvironmentIndex
                    if ($null -ne $updatedEnvironment) {
                        $selectedEnvironments[$selectedEnvironmentIndex] = Copy-DeploymentEnvironmentWithScheduledAnalysis `
                            -Environment $updatedEnvironment `
                            -ScheduledAnalysisEnabled $savedScheduledAnalysisEnabled
                    }
                }
                'Remove' {
                    $environmentName = [string]$selectedEnvironments[$selectedEnvironmentIndex].ShortName
                    if (Read-YesNo -Prompt "Remove deployment environment '$environmentName'?" -DefaultNo) {
                        $selectedEnvironments = @(
                            for ($index = 0; $index -lt $selectedEnvironments.Count; $index++) {
                                if ($index -ne $selectedEnvironmentIndex) { $selectedEnvironments[$index] }
                            }
                        )
                    }
                }
                'MoveUp' {
                    if ($selectedEnvironmentIndex -gt 0) {
                        $movedEnvironment = $selectedEnvironments[$selectedEnvironmentIndex]
                        $selectedEnvironments[$selectedEnvironmentIndex] = $selectedEnvironments[$selectedEnvironmentIndex - 1]
                        $selectedEnvironments[$selectedEnvironmentIndex - 1] = $movedEnvironment
                    }
                }
                'MoveDown' {
                    if ($selectedEnvironmentIndex -lt ($selectedEnvironments.Count - 1)) {
                        $movedEnvironment = $selectedEnvironments[$selectedEnvironmentIndex]
                        $selectedEnvironments[$selectedEnvironmentIndex] = $selectedEnvironments[$selectedEnvironmentIndex + 1]
                        $selectedEnvironments[$selectedEnvironmentIndex + 1] = $movedEnvironment
                    }
                }
            }
            continue
        }

        switch ($selectedAction.Kind) {
            'Add' {
                $newEnvironment = & $AddEnvironmentScriptBlock @($selectedEnvironments)
                if ($null -ne $newEnvironment) {
                    $selectedEnvironments += $newEnvironment
                }
            }
            'Clear' {
                $selectedEnvironments = @()
                Write-Host 'Environment list cleared.' -ForegroundColor Yellow
            }
            'Done' {
                return @(Set-DeploymentEnvironmentScheduledAnalysis -EnvironmentConfigurations $selectedEnvironments -DocRelativePath $DocRelativePath -Ref $Ref)
            }
        }
    }
}

function Get-DefaultBranchEnvironmentMappingsFromStrategy {
    <#
    .SYNOPSIS
        Creates suggested branch mappings without changing environment objects.
    .DESCRIPTION
        Simple assigns all non-null environments to MainBranch. GitflowLike assigns
        the first prod/production name match to MainBranch, the rest to DevelopBranch,
        and none to HotfixBranch. Without a production match main stays empty.
        Emits BranchName/Environments objects; this heuristic is not policy validation.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject], [object[]])]
    param(
        [Parameter(Mandatory)][ValidateSet('Simple', 'GitflowLike')][string]$Strategy,
        [Parameter(Mandatory)][array]$EnvironmentConfigurations,
        [Parameter()][string]$MainBranch = 'main',
        [Parameter()][string]$DevelopBranch = 'develop',
        [Parameter()][string]$HotfixBranch = 'hotfix'
    )

    $items = @($EnvironmentConfigurations | Where-Object { $null -ne $_ })

    if ($Strategy -eq 'Simple') {
        return @(
            [pscustomobject]@{
                BranchName   = $MainBranch
                Environments = @($items)
            }
        )
    }

    $prodCandidates = @($items | Where-Object {
        $shortName = if ($_.PSObject.Properties.Name -contains 'ShortName') { [string]$_.ShortName } else { '' }
        $friendlyName = if ($_.PSObject.Properties.Name -contains 'FriendlyName') { [string]$_.FriendlyName } else { '' }
        ($shortName -match '(?i)^prod$|production') -or ($friendlyName -match '(?i)^prod$|production')
    })

    $prodEnvironment = $prodCandidates | Select-Object -First 1
    $nonProd = @()
    foreach ($environment in $items) {
        if ($null -ne $prodEnvironment -and $environment -eq $prodEnvironment) {
            continue
        }

        $nonProd += $environment
    }

    $mappings = @(
        [pscustomobject]@{
            BranchName   = $DevelopBranch
            Environments = @($nonProd)
        },
        [pscustomobject]@{
            BranchName   = $HotfixBranch
            Environments = @()
        },
        [pscustomobject]@{
            BranchName   = $MainBranch
            Environments = @($(if ($prodEnvironment) { @($prodEnvironment) } else { @() }))
        }
    )

    if (-not $prodEnvironment) {
        $mappings[2].Environments = @()
    }

    return @($mappings)
}

function Test-BranchEnvironmentMappingDuplicate {
    # Only cross-branch deployment assignments conflict. DEV fields are not checked;
    # duplicate entries on one branch are allowed. Identity is normalized URL, falling
    # back to ShortName; blank identities are ignored and hashtable keys ignore case.
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory)][AllowEmptyCollection()][array]$BranchMappings
    )

    $assignedUrls = @{}
    foreach ($mapping in @($BranchMappings)) {
        $branchName = [string]$mapping.BranchName
        foreach ($environment in @($mapping.Environments)) {
            if ($null -eq $environment) {
                continue
            }

            $environmentUrl = [string](Get-OptionalObjectPropertyValue -InputObject $environment -PropertyName 'Url')
            $normalizedUrl = ConvertTo-NormalizedEnvironmentUrl -Url $environmentUrl
            if ([string]::IsNullOrWhiteSpace($normalizedUrl)) {
                $normalizedUrl = [string](Get-OptionalObjectPropertyValue -InputObject $environment -PropertyName 'ShortName')
            }

            if ([string]::IsNullOrWhiteSpace($normalizedUrl)) {
                continue
            }

            if ($assignedUrls.ContainsKey($normalizedUrl) -and $assignedUrls[$normalizedUrl] -ne $branchName) {
                return $true
            }

            $assignedUrls[$normalizedUrl] = $branchName
        }
    }

    return $false
}

function Get-BranchSetupDevEnvironment {
    <#
    .SYNOPSIS
        Reads the DEV environment a branch setup record currently configures.
    .DESCRIPTION
        Returns DevEnvironmentConfiguration even when it is explicitly null, because a
        saved null records that DEV was declined. ExistingDevEnvironment is discovery
        metadata and is returned only when the record omits the editable property.
    #>
    [CmdletBinding()]
    [OutputType([object])]
    param(
        [Parameter()][AllowNull()][object]$BranchState
    )

    if ($null -eq $BranchState) {
        return $null
    }

    $hasDevEnvironmentProperty = if ($BranchState -is [System.Collections.IDictionary]) {
        $BranchState.Contains('DevEnvironmentConfiguration')
    }
    else {
        @($BranchState.PSObject.Properties.Name) -contains 'DevEnvironmentConfiguration'
    }
    if ($hasDevEnvironmentProperty) {
        return Get-OptionalObjectPropertyValue -InputObject $BranchState -PropertyName 'DevEnvironmentConfiguration'
    }

    return Get-OptionalObjectPropertyValue -InputObject $BranchState -PropertyName 'ExistingDevEnvironment'
}

function Test-BranchEnvironmentConfigurationComplete {
    <#
    .SYNOPSIS
        Tests whether saved branch and environment records need no further editing.
    .DESCRIPTION
        Guided setup uses this for an existing repository so its branch and environment
        step starts complete when the saved configuration already contains every value
        the step's editors would otherwise ask for. Returns false when the legacy
        conversion failed because the mappings are unknown, no branch is present, a
        branch has neither a DEV nor a deployment environment, or an environment still
        needs input. Deployment targets may be assigned to only one branch. A declared
        DEV, deployment or enabled BUILD-validation environment is complete only with a
        short name, the target identity (Dataverse URL or Power Platform environment ID),
        credentials, and a service account when Dataverse is required, without pending
        provider configuration.
    .PARAMETER BranchStates
        Saved branch records. Each may expose DevEnvironmentConfiguration,
        DeploymentEnvironments or Environments, and BuildValidationEnabled with
        BuildValidationEnvironmentConfiguration or ExistingBuildValidationEnvironment.
        ExistingDevEnvironment is used only when DevEnvironmentConfiguration is omitted.
    .PARAMETER LegacyConfigurationConversion
        Optional legacy conversion result. Only Status Failed makes the state incomplete.
    .PARAMETER RequiresDataverse
        When false, environments must have PowerPlatformEnvironmentId and a credential
        instead of a Dataverse URL and service account.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter()][AllowNull()][object[]]$BranchStates,
        [Parameter()][AllowNull()][object]$LegacyConfigurationConversion,
        [Parameter()][bool]$RequiresDataverse = $true
    )

    $conversionStatus = [string](Get-OptionalObjectPropertyValue -InputObject $LegacyConfigurationConversion -PropertyName 'Status')
    if ($conversionStatus -eq 'Failed') {
        return $false
    }

    $branchStates = @($BranchStates | Where-Object { $null -ne $_ })
    if ($branchStates.Count -eq 0) {
        return $false
    }

    $branchMappingsForValidation = @()
    foreach ($branchState in $branchStates) {
        $branchName = [string](Get-OptionalObjectPropertyValue -InputObject $branchState -PropertyName 'BranchName')
        if ([string]::IsNullOrWhiteSpace($branchName)) {
            return $false
        }

        $devEnvironment = Get-BranchSetupDevEnvironment -BranchState $branchState

        $deploymentEnvironmentsValue = Get-OptionalObjectPropertyValue -InputObject $branchState -PropertyName 'DeploymentEnvironments'
        if ($null -eq $deploymentEnvironmentsValue) {
            $deploymentEnvironmentsValue = Get-OptionalObjectPropertyValue -InputObject $branchState -PropertyName 'Environments'
        }
        $deploymentEnvironments = @($deploymentEnvironmentsValue | Where-Object { $null -ne $_ })

        if (-not $devEnvironment -and $deploymentEnvironments.Count -eq 0) {
            return $false
        }

        $branchMappingsForValidation += [pscustomobject]@{
            BranchName   = $branchName
            Environments = @($deploymentEnvironments)
        }

        $environmentsToCheck = @()
        if ($devEnvironment) {
            $environmentsToCheck += $devEnvironment
        }
        $environmentsToCheck += $deploymentEnvironments
        if ([bool](Get-OptionalObjectPropertyValue -InputObject $branchState -PropertyName 'BuildValidationEnabled')) {
            $buildValidationEnvironment = Get-OptionalObjectPropertyValue -InputObject $branchState -PropertyName 'BuildValidationEnvironmentConfiguration'
            if (-not $buildValidationEnvironment) {
                $buildValidationEnvironment = Get-OptionalObjectPropertyValue -InputObject $branchState -PropertyName 'ExistingBuildValidationEnvironment'
            }
            if (-not $buildValidationEnvironment) {
                return $false
            }
            $environmentsToCheck += $buildValidationEnvironment
        }

        foreach ($environment in $environmentsToCheck) {
            if ([string]::IsNullOrWhiteSpace([string](Get-OptionalObjectPropertyValue -InputObject $environment -PropertyName 'ShortName'))) {
                return $false
            }
            if ($RequiresDataverse) {
                if ([string]::IsNullOrWhiteSpace([string](Get-OptionalObjectPropertyValue -InputObject $environment -PropertyName 'Url'))) {
                    return $false
                }
            }
            elseif (-not (Test-SetupPowerPlatformEnvironmentId -EnvironmentId ([string](Get-OptionalObjectPropertyValue -InputObject $environment -PropertyName 'PowerPlatformEnvironmentId')))) {
                return $false
            }
            if ($null -eq (Get-OptionalObjectPropertyValue -InputObject $environment -PropertyName 'Credentials')) {
                return $false
            }
            if ($RequiresDataverse -and [string]::IsNullOrWhiteSpace([string](Get-OptionalObjectPropertyValue -InputObject $environment -PropertyName 'ServiceAccountUPN'))) {
                return $false
            }
            if ([bool](Get-OptionalObjectPropertyValue -InputObject $environment -PropertyName 'ConfigurationPending')) {
                return $false
            }
        }
    }

    return -not (Test-BranchEnvironmentMappingDuplicate -BranchMappings $branchMappingsForValidation)
}

function Show-BranchEnvironmentMappingTable {
    # Only the editable DEV configuration is displayed; discovery metadata must not
    # show a DEV environment after the user declined one for the branch. This is a
    # display projection only; an absent DEV renders as <none>, not an error.
    [CmdletBinding()]
    param(
        [Parameter()][array]$BranchMappings
    )

    Initialize-SpectreConsole

    $items = @($BranchMappings)
    if ($items.Count -eq 0) {
        [Spectre.Console.AnsiConsole]::MarkupLine('[grey]No branch mappings configured yet.[/]')
        return
    }

    $table = New-SpectreTable -Columns @('Branch', 'DEV environment', 'Deployment environments', 'BUILD validation')
    foreach ($mapping in $items) {
        $branchName = [string]$mapping.BranchName
        $devEnvironmentLabel = '<none>'

        $devEnvironment = Get-BranchSetupDevEnvironment -BranchState $mapping

        if ($devEnvironment) {
            if ($devEnvironment.PSObject.Properties.Name -contains 'ShortName' -and -not [string]::IsNullOrWhiteSpace([string]$devEnvironment.ShortName)) {
                $devEnvironmentLabel = [string]$devEnvironment.ShortName
            }
            elseif ($devEnvironment.PSObject.Properties.Name -contains 'FriendlyName' -and -not [string]::IsNullOrWhiteSpace([string]$devEnvironment.FriendlyName)) {
                $devEnvironmentLabel = [string]$devEnvironment.FriendlyName
            }
            elseif ($devEnvironment.PSObject.Properties.Name -contains 'Name' -and -not [string]::IsNullOrWhiteSpace([string]$devEnvironment.Name)) {
                $devEnvironmentLabel = [string]$devEnvironment.Name
            }
            elseif ($devEnvironment.PSObject.Properties.Name -contains 'Url' -and -not [string]::IsNullOrWhiteSpace([string]$devEnvironment.Url)) {
                $devEnvironmentLabel = [string]$devEnvironment.Url
            }
        }

        $environments = @($mapping.Environments)
        $environmentNames = @($environments | ForEach-Object {
            if ($null -eq $_) { return $null }
            if ($_.PSObject.Properties.Name -contains 'ShortName' -and -not [string]::IsNullOrWhiteSpace([string]$_.ShortName)) {
                return [string]$_.ShortName
            }
            return [string]$_.FriendlyName
        } | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })

        $buildValidationLabel = 'Disabled'
        if ($mapping.PSObject.Properties.Name -contains 'BuildValidationEnabled' -and $mapping.BuildValidationEnabled) {
            $buildValidationLabel = [string]$mapping.BuildValidationEnvironmentName
            if ([string]::IsNullOrWhiteSpace($buildValidationLabel)) {
                $buildValidationLabel = 'Enabled'
            }
            if (-not [string]::IsNullOrWhiteSpace([string]$mapping.BuildValidationBaselineRelease)) {
                $buildValidationLabel += " (baseline: $([string]$mapping.BuildValidationBaselineRelease))"
            }
        }

        Add-SpectreTableRow -Table $table -Cells @(
            $branchName,
            $devEnvironmentLabel,
            $(if ($environmentNames.Count -gt 0) { $environmentNames -join ', ' } else { '<none>' }),
            $buildValidationLabel
        )
    }

    [Spectre.Console.AnsiConsole]::Write($table)
}

function Get-SetupEnvironmentConfigurationSummary {
    <#
    .SYNOPSIS
        Summarizes environment configuration for a setup menu row.
    .DESCRIPTION
        Joins the selected Dataverse environment, credential metadata, service account
        and, when requested, the BUILD baseline without field-name prefixes or secrets.
        Present values are shown as-is; missing values are described, for example
        'no credentials', so a hyphen-separated list remains readable.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter()][AllowNull()][object]$EnvironmentConfiguration,
        [Parameter()][switch]$IncludeBaseline,
        [Parameter()][AllowEmptyString()][string]$BaselineRelease = '',
        [Parameter()][switch]$BaselineConfigured
    )

    $friendlyName = [string](Get-OptionalObjectPropertyValue -InputObject $EnvironmentConfiguration -PropertyName 'FriendlyName')
    $environmentUrl = [string](Get-OptionalObjectPropertyValue -InputObject $EnvironmentConfiguration -PropertyName 'Url')
    $powerPlatformEnvironmentId = [string](Get-OptionalObjectPropertyValue -InputObject $EnvironmentConfiguration -PropertyName 'PowerPlatformEnvironmentId')
    if ([string]::IsNullOrWhiteSpace($environmentUrl) -and -not [string]::IsNullOrWhiteSpace($powerPlatformEnvironmentId)) {
        $environmentUrl = $powerPlatformEnvironmentId
    }
    $dataverseEnvironment = if (-not [string]::IsNullOrWhiteSpace($friendlyName) -and -not [string]::IsNullOrWhiteSpace($environmentUrl)) {
        "$friendlyName ($environmentUrl)"
    }
    elseif (-not [string]::IsNullOrWhiteSpace($friendlyName)) {
        $friendlyName
    }
    elseif (-not [string]::IsNullOrWhiteSpace($environmentUrl)) {
        $environmentUrl
    }
    else {
        'Environment not configured'
    }

    $credentials = Get-OptionalObjectPropertyValue -InputObject $EnvironmentConfiguration -PropertyName 'Credentials'
    $credentialSummary = if ($credentials) {
        [string](Get-CredentialSummaryText -Credentials $credentials)
    }
    else {
        'no credentials'
    }
    if ([string]::IsNullOrWhiteSpace($credentialSummary)) {
        $credentialSummary = 'configured'
    }

    $serviceAccount = [string](Get-OptionalObjectPropertyValue -InputObject $EnvironmentConfiguration -PropertyName 'ServiceAccountUPN')
    if ([string]::IsNullOrWhiteSpace($serviceAccount)) {
        $serviceAccount = 'no service account'
    }
    else {
        $serviceAccountBusinessUnit = ([string](Get-OptionalObjectPropertyValue -InputObject $EnvironmentConfiguration -PropertyName 'ServiceAccountBusinessUnit')).Trim()
        if (-not [string]::IsNullOrWhiteSpace($serviceAccountBusinessUnit)) {
            $serviceAccount = "$serviceAccount (BU: $serviceAccountBusinessUnit)"
        }
    }

    $summaryParts = @(
        $dataverseEnvironment
        $credentialSummary
        $serviceAccount
    )
    if ($IncludeBaseline) {
        $baselineSummary = if (-not $BaselineConfigured) {
            'baseline not configured'
        }
        elseif ([string]::IsNullOrWhiteSpace($BaselineRelease)) {
            'no baseline'
        }
        else {
            "baseline $BaselineRelease"
        }
        $summaryParts += $baselineSummary
    }

    return ($summaryParts -join ' - ')
}

function Invoke-SetupEnvironmentConfigurationWizard {
    <#
    .SYNOPSIS
        Edits the parts of one environment configuration in order.
    .DESCRIPTION
        Uses a nested wizard so environment selection, editable target names,
        credentials, service-account ownership, an optional service-account business
        unit, and an optional BUILD baseline have independent completion summaries.
        Dataverse-required environments select a Dataverse URL and require a service
        account. Dataverse-independent environments select a Power Platform environment
        ID and omit service-account steps. An empty business unit means the root
        business unit and is complete by default. A generated target name is locked
        and pre-completed. Changing the configured environment clears credentials and
        service-account ownership selected for a different environment. Done returns
        the updated state; cancelling returns null to the calling editor.
        OptionalConfiguration adds a leading enable decision with explicit enable and
        decline choices; the remaining steps stay unavailable until DEV is enabled,
        and declining cancels this detail wizard without configuring the branch.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'SelectCredentialsAction', Justification = 'Captured by the nested credential step.')]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'Suppressions', Justification = 'Captured by the nested identity confirmation callbacks.')]
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][string]$Title,
        [Parameter()][scriptblock]$SelectDataverseEnvironmentAction,
        [Parameter()][scriptblock]$SelectPowerPlatformEnvironmentAction,
        [Parameter()][bool]$RequiresDataverse = $true,
        [Parameter()][AllowNull()][object]$InitialConfiguration,
        [Parameter()][AllowEmptyString()][string]$InitialTargetName = '',
        [Parameter()][string]$DataverseEnvironmentStepName = 'Dataverse environment',
        [Parameter()][string]$PowerPlatformEnvironmentStepName = 'Power Platform environment',
        [Parameter()][scriptblock]$SelectTargetNameAction,
        [Parameter()][string]$TargetNameStepName = 'Target name',
        [Parameter()][switch]$TargetNameIsFixed,
        [Parameter(Mandatory)][scriptblock]$SelectCredentialsAction,
        [Parameter()][scriptblock]$SelectServiceAccountAction,
        [Parameter()][scriptblock]$SelectServiceAccountBusinessUnitAction,
        [Parameter()][scriptblock]$SelectBaselineAction,
        [Parameter()][AllowEmptyString()][string]$InitialBaselineRelease = '',
        [Parameter()][switch]$BaselineConfigured,
        [Parameter()][switch]$OptionalConfiguration,
        [Parameter()][AllowEmptyCollection()][object[]]$Suppressions = @(),
        [Parameter()][string]$HelpDocRelativePath,
        [Parameter()][string]$HelpRef
    )
    if ($RequiresDataverse -and -not $SelectDataverseEnvironmentAction) {
        throw 'SelectDataverseEnvironmentAction is required when RequiresDataverse is true.'
    }
    if (-not $RequiresDataverse -and -not $SelectPowerPlatformEnvironmentAction) {
        throw 'SelectPowerPlatformEnvironmentAction is required when RequiresDataverse is false.'
    }
    if ($RequiresDataverse -and -not $SelectServiceAccountAction) {
        throw 'SelectServiceAccountAction is required when RequiresDataverse is true.'
    }

    # Bind commands now: closures created below cannot resolve sibling setup functions at invocation time.
    $requestSetupWizardBackCommand = Get-SetupCommandBinding -Name Request-SetupWizardBack
    $requestSetupWizardCancelCommand = Get-SetupCommandBinding -Name Request-SetupWizardCancel
    $selectFromMenuCommand = Get-SetupCommandBinding -Name Select-FromMenu
    $confirmIdentityReuseCommand = Get-SetupCommandBinding -Name Confirm-EnvironmentIdentityReuse

    $normalizeEnvironmentUrlScriptBlock = (Get-Command ConvertTo-NormalizedEnvironmentUrl -CommandType Function -ErrorAction Stop).ScriptBlock
    $normalizeEnvironmentIdScriptBlock = (Get-Command ConvertTo-NormalizedPowerPlatformEnvironmentId -CommandType Function -ErrorAction Stop).ScriptBlock
    $credentialSummaryScriptBlock = (Get-Command Get-CredentialSummaryText -CommandType Function -ErrorAction Stop).ScriptBlock
    $targetName = [string](Get-OptionalObjectPropertyValue -InputObject $InitialConfiguration -PropertyName 'ShortName')
    if ([string]::IsNullOrWhiteSpace($targetName)) {
        $targetName = $InitialTargetName
    }

    $environmentState = [pscustomobject]@{
        ShortName                    = $targetName
        FriendlyName                 = [string](Get-OptionalObjectPropertyValue -InputObject $InitialConfiguration -PropertyName 'FriendlyName')
        Url                          = ConvertTo-NormalizedEnvironmentUrl -Url ([string](Get-OptionalObjectPropertyValue -InputObject $InitialConfiguration -PropertyName 'Url'))
        PowerPlatformEnvironmentId   = ConvertTo-NormalizedPowerPlatformEnvironmentId -EnvironmentId ([string](Get-OptionalObjectPropertyValue -InputObject $InitialConfiguration -PropertyName 'PowerPlatformEnvironmentId'))
        Credentials                  = Get-OptionalObjectPropertyValue -InputObject $InitialConfiguration -PropertyName 'Credentials'
        ServiceAccountUPN            = [string](Get-OptionalObjectPropertyValue -InputObject $InitialConfiguration -PropertyName 'ServiceAccountUPN')
        ServiceAccountBusinessUnit   = ([string](Get-OptionalObjectPropertyValue -InputObject $InitialConfiguration -PropertyName 'ServiceAccountBusinessUnit')).Trim()
        BaselineRelease              = $InitialBaselineRelease
        BaselineConfigured           = [bool]$BaselineConfigured
    }

    $steps = [System.Collections.Generic.List[object]]::new()
    if ($OptionalConfiguration) {
        $optionalConfigurationState = [pscustomobject]@{ Enabled = $false }
        $devEnvironmentDescription = if ($RequiresDataverse) { "the branch's Dataverse environment" } else { "the branch's Power Platform environment" }
        $steps.Add([pscustomobject]@{
            Name = 'Enable DEV environment'
            IsComplete = $false
            Summary = {
                if ($optionalConfigurationState.Enabled) {
                    return 'Enabled'
                }
                return 'Not enabled'
            }.GetNewClosure()
            Action = {
                $enableChoice = & $selectFromMenuCommand `
                    -Title $Title `
                    -Items @(
                        "Enable DEV environment (recommended) - configure $devEnvironmentDescription"
                        'Do not enable DEV environment - this branch cannot export or provide solutions'
                    ) `
                    -PromptGuidanceLines @(
                        'Only branches with a DEV environment can be the solution source.'
                        'Deployment targets and BUILD validation can still be configured without DEV.'
                        'You can enable DEV later from the branch mapping menu.'
                    ) `
                    -PromptGuidanceDocRelativePath $HelpDocRelativePath `
                    -PromptGuidanceRef $HelpRef
                if ($null -eq $enableChoice) {
                    & $requestSetupWizardBackCommand
                }
                if ($enableChoice -eq 1) {
                    & $requestSetupWizardCancelCommand
                }
                $optionalConfigurationState.Enabled = $true
            }.GetNewClosure()
        })
    }
    $steps.Add([pscustomobject]@{
        Name = $(if ($RequiresDataverse) { $DataverseEnvironmentStepName } else { $PowerPlatformEnvironmentStepName })
        IsComplete = if ($RequiresDataverse) { -not [string]::IsNullOrWhiteSpace($environmentState.Url) } else { -not [string]::IsNullOrWhiteSpace($environmentState.PowerPlatformEnvironmentId) }
        Summary = {
            if ($RequiresDataverse) {
                if ([string]::IsNullOrWhiteSpace($environmentState.Url)) {
                    return 'Not selected'
                }
                if ([string]::IsNullOrWhiteSpace($environmentState.FriendlyName)) {
                    return $environmentState.Url
                }
                return "$($environmentState.FriendlyName) ($($environmentState.Url))"
            }
            if ([string]::IsNullOrWhiteSpace($environmentState.PowerPlatformEnvironmentId)) {
                return 'Not selected'
            }
            if ([string]::IsNullOrWhiteSpace($environmentState.FriendlyName)) {
                return $environmentState.PowerPlatformEnvironmentId
            }
            return "$($environmentState.FriendlyName) ($($environmentState.PowerPlatformEnvironmentId))"
        }.GetNewClosure()
        Action = {
            if ($RequiresDataverse) {
                $selectedEnvironment = & $SelectDataverseEnvironmentAction $environmentState
                if ($null -eq $selectedEnvironment) {
                    & $requestSetupWizardBackCommand
                }

                $selectedUrl = [string](& $normalizeEnvironmentUrlScriptBlock -Url ([string]$selectedEnvironment.Url))
                if ([string]::IsNullOrWhiteSpace($selectedUrl)) {
                    & $requestSetupWizardBackCommand
                }

                if (
                    -not [string]::IsNullOrWhiteSpace($environmentState.Url) -and
                    $selectedUrl -ine $environmentState.Url
                ) {
                    $environmentState.Credentials = $null
                    $environmentState.ServiceAccountUPN = ''
                    $environmentState.ServiceAccountBusinessUnit = ''
                }
                $environmentState.FriendlyName = [string]$selectedEnvironment.FriendlyName
                $environmentState.Url = $selectedUrl
            }
            else {
                $selectedEnvironment = & $SelectPowerPlatformEnvironmentAction $environmentState
                if ($null -eq $selectedEnvironment) {
                    & $requestSetupWizardBackCommand
                }

                $selectedEnvironmentId = [string](& $normalizeEnvironmentIdScriptBlock -EnvironmentId ([string]$selectedEnvironment.PowerPlatformEnvironmentId))
                if ([string]::IsNullOrWhiteSpace($selectedEnvironmentId)) {
                    & $requestSetupWizardBackCommand
                }

                if (
                    -not [string]::IsNullOrWhiteSpace($environmentState.PowerPlatformEnvironmentId) -and
                    $selectedEnvironmentId -ine $environmentState.PowerPlatformEnvironmentId
                ) {
                    $environmentState.Credentials = $null
                    $environmentState.ServiceAccountUPN = ''
                    $environmentState.ServiceAccountBusinessUnit = ''
                }
                $environmentState.FriendlyName = [string]$selectedEnvironment.FriendlyName
                $environmentState.PowerPlatformEnvironmentId = $selectedEnvironmentId
            }
        }.GetNewClosure()
    })

    if ($SelectTargetNameAction -or $TargetNameIsFixed) {
        $targetNameStep = [pscustomobject]@{
            Name = $TargetNameStepName
            IsComplete = -not [string]::IsNullOrWhiteSpace($environmentState.ShortName)
            IsLocked = [bool]$TargetNameIsFixed
            Summary = {
                if ([string]::IsNullOrWhiteSpace($environmentState.ShortName)) {
                    return 'Not configured'
                }
                if ($TargetNameIsFixed) {
                    return "$($environmentState.ShortName) (generated from branch)"
                }
                return $environmentState.ShortName
            }.GetNewClosure()
            Action = if ($SelectTargetNameAction) {
                {
                $selectedTargetName = [string](& $SelectTargetNameAction $environmentState)
                if ([string]::IsNullOrWhiteSpace($selectedTargetName)) {
                    & $requestSetupWizardBackCommand
                }
                $environmentState.ShortName = $selectedTargetName.Trim()
                }.GetNewClosure()
            }
            else {
                { & $requestSetupWizardBackCommand }.GetNewClosure()
            }
        }
        $steps.Add($targetNameStep)
    }

    $steps.Add([pscustomobject]@{
        Name = 'Credentials'
        IsComplete = $null -ne $environmentState.Credentials
        Summary = {
            if ($null -eq $environmentState.Credentials) {
                return 'Not configured'
            }
            $summary = [string](& $credentialSummaryScriptBlock -Credentials $environmentState.Credentials)
            if ([string]::IsNullOrWhiteSpace($summary)) {
                return 'Configured'
            }
            return $summary
        }.GetNewClosure()
        Action = {
            while ($true) {
                $selectedCredentials = & $SelectCredentialsAction $environmentState
                if ($null -eq $selectedCredentials) {
                    & $requestSetupWizardBackCommand
                }
                $environmentState.Credentials = $selectedCredentials
                # Warn at once when another environment already uses this service principal.
                if (& $confirmIdentityReuseCommand -EnvironmentState $environmentState -Suppressions $Suppressions) { break }
            }
        }.GetNewClosure()
    })
    if ($RequiresDataverse) {
        $steps.Add([pscustomobject]@{
            Name = 'Service account'
            IsComplete = -not [string]::IsNullOrWhiteSpace($environmentState.ServiceAccountUPN)
            Summary = {
                if ([string]::IsNullOrWhiteSpace($environmentState.ServiceAccountUPN)) {
                    return 'Not configured'
                }
                return $environmentState.ServiceAccountUPN
            }.GetNewClosure()
            Action = {
                while ($true) {
                    $selectedServiceAccount = [string](& $SelectServiceAccountAction $environmentState)
                    if ([string]::IsNullOrWhiteSpace($selectedServiceAccount)) {
                        & $requestSetupWizardBackCommand
                    }
                    $environmentState.ServiceAccountUPN = $selectedServiceAccount.Trim()
                    # Warn at once when another environment already uses this service account.
                    if (& $confirmIdentityReuseCommand -EnvironmentState $environmentState -Suppressions $Suppressions) { break }
                }
            }.GetNewClosure()
        })
        if ($SelectServiceAccountBusinessUnitAction) {
            $steps.Add([pscustomobject]@{
                Name = 'Service account business unit'
                IsComplete = $true
                Summary = {
                    if ([string]::IsNullOrWhiteSpace($environmentState.ServiceAccountBusinessUnit)) {
                        return 'Root business unit (default)'
                    }
                    return $environmentState.ServiceAccountBusinessUnit
                }.GetNewClosure()
                Action = {
                    $selectedBusinessUnit = & $SelectServiceAccountBusinessUnitAction $environmentState
                    $environmentState.ServiceAccountBusinessUnit = ([string]$selectedBusinessUnit).Trim()
                }.GetNewClosure()
            })
        }
    }

    if ($SelectBaselineAction) {
        $steps.Add([pscustomobject]@{
            Name = 'BUILD baseline'
            IsComplete = [bool]$environmentState.BaselineConfigured
            Summary = {
                if (-not $environmentState.BaselineConfigured) {
                    return 'Not configured'
                }
                if ([string]::IsNullOrWhiteSpace($environmentState.BaselineRelease)) {
                    return 'No baseline'
                }
                return $environmentState.BaselineRelease
            }.GetNewClosure()
            Action = {
                $selectedBaseline = & $SelectBaselineAction $environmentState
                if ($null -eq $selectedBaseline) {
                    & $requestSetupWizardBackCommand
                }
                $environmentState.BaselineRelease = [string]$selectedBaseline
                $environmentState.BaselineConfigured = $true
            }.GetNewClosure()
        })
    }

    $applyAction = { return $environmentState }.GetNewClosure()
    $cancelActionName = if ($OptionalConfiguration) { 'Do not enable DEV environment' } else { '' }
    return Invoke-SetupWizard `
        -Title $Title `
        -Steps @($steps.ToArray()) `
        -ApplyAction $applyAction `
        -ApplyActionName 'Done' `
        -CancelActionName $cancelActionName `
        -RequireSequentialSteps `
        -ReturnToCaller `
        -HelpDocRelativePath $HelpDocRelativePath `
        -HelpRef $HelpRef
}

function Update-SetupDataverseRuntimeValueRequirementState {
    <#
    .SYNOPSIS
        Loads runtime-value requirements for the saved solution selection.
    .DESCRIPTION
        Uses the configured DEV environments to resolve saved solution names without
        opening the solution picker. The requirements are refreshed when either the
        solution selection or its available DEV environments change.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Updates only the in-memory solution data object; it has no external side effects.')]
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter()][AllowNull()][object]$SolutionData,
        [Parameter()][AllowNull()][object[]]$BranchStates,
        [Parameter(Mandatory)][scriptblock]$DiscoverSolutionsScriptBlock,
        [Parameter()][AllowEmptyCollection()][object[]]$Suppressions = @()
    )

    if ($null -eq $SolutionData) {
        return ''
    }

    $solutionNames = [System.Collections.Generic.List[string]]::new()
    $seenSolutionNames = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    foreach ($solution in @(Get-OptionalObjectPropertyValue -InputObject $SolutionData -PropertyName 'Solutions')) {
        $name = if ($solution -is [string]) {
            [string]$solution
        }
        else {
            [string](Get-OptionalObjectPropertyValue -InputObject $solution -PropertyName 'name')
        }
        if (-not [string]::IsNullOrWhiteSpace($name) -and $seenSolutionNames.Add($name)) {
            $solutionNames.Add($name)
        }
    }

    $developmentEnvironments = @(
        foreach ($branchState in @($BranchStates)) {
            if ($null -eq $branchState) {
                continue
            }

            $environment = Get-BranchSetupDevEnvironment -BranchState $branchState
            $url = [string](Get-OptionalObjectPropertyValue -InputObject $environment -PropertyName 'Url')
            if ([string]::IsNullOrWhiteSpace($url)) {
                $endpoints = Get-OptionalObjectPropertyValue -InputObject $environment -PropertyName 'Endpoints'
                $url = [string](Get-OptionalObjectPropertyValue -InputObject $endpoints -PropertyName 'WebApplication')
            }
            if ([string]::IsNullOrWhiteSpace($url)) {
                continue
            }

            [pscustomobject]@{
                BranchState = $branchState
                BranchName = [string](Get-OptionalObjectPropertyValue -InputObject $branchState -PropertyName 'BranchName')
                Environment = $environment
                Url = $url.TrimEnd('/')
            }
        }
    )
    $suppressionSignature = @($Suppressions | ForEach-Object {
            if ($null -eq $_) { return }
            [ordered]@{
                id     = [string](Get-OptionalObjectPropertyValue -InputObject $_ -PropertyName 'id')
                scope  = [string](Get-OptionalObjectPropertyValue -InputObject $_ -PropertyName 'scope')
                reason = [string](Get-OptionalObjectPropertyValue -InputObject $_ -PropertyName 'reason')
            }
        })
    $inputSignature = [ordered]@{
        Solutions = @($solutionNames.ToArray())
        DevelopmentEnvironments = @($developmentEnvironments | ForEach-Object {
                [ordered]@{
                    BranchName = $_.BranchName
                    Url = $_.Url
                }
            })
        WarningSuppressions = @($suppressionSignature)
    } | ConvertTo-Json -Depth 6 -Compress

    $cachedSignature = [string](Get-OptionalObjectPropertyValue -InputObject $SolutionData -PropertyName 'RuntimeValueRequirementsInputSignature')
    if ($cachedSignature -ceq $inputSignature) {
        return [string](Get-OptionalObjectPropertyValue -InputObject $SolutionData -PropertyName 'RuntimeValueRequirementsWarning')
    }

    if ($solutionNames.Count -eq 0) {
        $SolutionData | Add-Member -MemberType NoteProperty -Name 'RuntimeValueRequirements' -Value @() -Force
        $SolutionData | Add-Member -MemberType NoteProperty -Name 'RuntimeValueRequirementsWarning' -Value '' -Force
        $SolutionData | Add-Member -MemberType NoteProperty -Name 'RuntimeValueRequirementsInputSignature' -Value $inputSignature -Force
        return ''
    }

    $existingRequirementProperty = $SolutionData.PSObject.Properties['RuntimeValueRequirements']
    $existingRecords = @((Get-OptionalObjectPropertyValue -InputObject $SolutionData -PropertyName 'SolutionRecords'))
    $existingRecordNames = @(
        foreach ($record in $existingRecords) {
            $name = [string](Get-OptionalObjectPropertyValue -InputObject $record -PropertyName 'uniquename')
            if ([string]::IsNullOrWhiteSpace($name)) {
                $name = [string](Get-OptionalObjectPropertyValue -InputObject $record -PropertyName 'name')
            }
            if (-not [string]::IsNullOrWhiteSpace($name)) {
                $name
            }
        }
    )
    $existingEnvironmentUrl = [string](Get-OptionalObjectPropertyValue -InputObject $SolutionData -PropertyName 'EnvironmentUrl')
    $existingEnvironmentUrl = $existingEnvironmentUrl.TrimEnd('/')
    $hasCurrentRequirements = (
        $null -ne $existingRequirementProperty -and
        $existingRecordNames.Count -eq $solutionNames.Count -and
        (($existingRecordNames -join [char]31) -ieq ($solutionNames.ToArray() -join [char]31)) -and
        @($developmentEnvironments | Where-Object { $_.Url -ieq $existingEnvironmentUrl }).Count -gt 0
    )
    if ($hasCurrentRequirements) {
        $SolutionData | Add-Member -MemberType NoteProperty -Name 'RuntimeValueRequirementsInputSignature' -Value $inputSignature -Force
        return [string](Get-OptionalObjectPropertyValue -InputObject $SolutionData -PropertyName 'RuntimeValueRequirementsWarning')
    }

    $SolutionData | Add-Member -MemberType NoteProperty -Name 'RuntimeValueRequirements' -Value @() -Force
    $SolutionData | Add-Member -MemberType NoteProperty -Name 'RuntimeValueRequirementsWarning' -Value '' -Force
    $SolutionData | Add-Member -MemberType NoteProperty -Name 'SolutionRecords' -Value @() -Force
    $SolutionData | Add-Member -MemberType NoteProperty -Name 'EnvironmentUrl' -Value '' -Force
    $SolutionData | Add-Member -MemberType NoteProperty -Name 'EnvironmentFriendlyName' -Value '' -Force

    if ($developmentEnvironments.Count -eq 0) {
        $warningSource = "Environment values for solution(s) '$($solutionNames -join "', '")' could not be checked because no configured branch has a DEV environment."
        $diagnosticConfiguration = [ordered]@{ warningSuppressions = @($Suppressions) }
        $diagnosticFindings = @(Get-AlmConfigurationDiagnostic -Configuration $diagnosticConfiguration -RepositoryRoot '.' -Facts @{ RuntimeValueAssessmentFailure = $warningSource } |
                Where-Object { $_.Code -eq 'ALM-033' })
        $warning = if ($diagnosticFindings.Count -gt 0) { "[$($diagnosticFindings[0].Code)] $([string]$diagnosticFindings[0].Message)" } else { '' }
        $SolutionData | Add-Member -MemberType NoteProperty -Name 'RuntimeValueRequirementsWarning' -Value $warning -Force
        $SolutionData | Add-Member -MemberType NoteProperty -Name 'RuntimeValueRequirementsInputSignature' -Value $inputSignature -Force
        return $warning
    }

    $discoveryFailures = [System.Collections.Generic.List[string]]::new()
    foreach ($candidate in $developmentEnvironments) {
        $branchName = if ([string]::IsNullOrWhiteSpace($candidate.BranchName)) { 'a branch' } else { "branch '$($candidate.BranchName)'" }
        try {
            $discovery = & $DiscoverSolutionsScriptBlock $candidate.BranchState $candidate.Environment
            if (-not $discovery -or -not [bool](Get-OptionalObjectPropertyValue -InputObject $discovery -PropertyName 'HasEligibleSolutions')) {
                $discoveryFailures.Add("$branchName has no discoverable unmanaged solutions.")
                continue
            }

            $availableByName = [System.Collections.Generic.Dictionary[string, object]]::new([System.StringComparer]::OrdinalIgnoreCase)
            foreach ($availableSolution in @(Get-OptionalObjectPropertyValue -InputObject $discovery -PropertyName 'AvailableSolutions')) {
                $availableName = [string](Get-OptionalObjectPropertyValue -InputObject $availableSolution -PropertyName 'uniquename')
                if (-not [string]::IsNullOrWhiteSpace($availableName) -and -not $availableByName.ContainsKey($availableName)) {
                    $availableByName.Add($availableName, $availableSolution)
                }
            }

            $selectedRecords = [System.Collections.Generic.List[object]]::new()
            $missingNames = [System.Collections.Generic.List[string]]::new()
            foreach ($solutionName in $solutionNames) {
                if ($availableByName.ContainsKey($solutionName)) {
                    $selectedRecords.Add($availableByName[$solutionName])
                }
                else {
                    $missingNames.Add($solutionName)
                }
            }
            if ($missingNames.Count -gt 0) {
                $discoveryFailures.Add("$branchName does not contain the configured solution(s) '$($missingNames -join "', '")'.")
                continue
            }

            $connection = Get-OptionalObjectPropertyValue -InputObject $discovery -PropertyName 'Connection'
            if ($null -eq $connection) {
                throw 'Dataverse discovery did not return a connection.'
            }
            $getRuntimeValueRequirementCommand = Get-SetupCommandBinding -Name 'Get-SetupDataverseRuntimeValueRequirement'
            $requirements = @(& $getRuntimeValueRequirementCommand -Connection $connection -SolutionRecords $selectedRecords.ToArray())

            $SolutionData | Add-Member -MemberType NoteProperty -Name 'RuntimeValueRequirements' -Value $requirements -Force
            $SolutionData | Add-Member -MemberType NoteProperty -Name 'RuntimeValueRequirementsWarning' -Value '' -Force
            $SolutionData | Add-Member -MemberType NoteProperty -Name 'RuntimeValueRequirementsInputSignature' -Value $inputSignature -Force
            $SolutionData | Add-Member -MemberType NoteProperty -Name 'SolutionRecords' -Value $selectedRecords.ToArray() -Force
            $SolutionData | Add-Member -MemberType NoteProperty -Name 'EnvironmentUrl' -Value ([string](Get-OptionalObjectPropertyValue -InputObject $discovery -PropertyName 'EnvironmentUrl')) -Force
            $SolutionData | Add-Member -MemberType NoteProperty -Name 'EnvironmentFriendlyName' -Value ([string](Get-OptionalObjectPropertyValue -InputObject $discovery -PropertyName 'EnvironmentFriendlyName')) -Force
            $SolutionData | Add-Member -MemberType NoteProperty -Name 'SolutionRuntimeRequirementsSourceBranch' -Value $candidate.BranchName -Force
            return ''
        }
        catch {
            if ((Test-IsSetupWizardBackException -Exception $_.Exception) -or (Test-IsUserInterruptException -Exception $_.Exception)) {
                throw
            }
            $discoveryFailures.Add("Values for branch '$branchName' could not be read: $($_.Exception.Message)")
        }
    }

    $warningSource = "Environment values for solution(s) '$($solutionNames -join "', '")' could not be checked. $($discoveryFailures -join ' ')"
    $diagnosticConfiguration = [ordered]@{ warningSuppressions = @($Suppressions) }
    $diagnosticFindings = @(Get-AlmConfigurationDiagnostic -Configuration $diagnosticConfiguration -RepositoryRoot '.' -Facts @{ RuntimeValueAssessmentFailure = $warningSource } |
            Where-Object { $_.Code -eq 'ALM-033' })
    $warning = if ($diagnosticFindings.Count -gt 0) { "[$($diagnosticFindings[0].Code)] $([string]$diagnosticFindings[0].Message)" } else { '' }
    $SolutionData | Add-Member -MemberType NoteProperty -Name 'RuntimeValueRequirementsWarning' -Value $warning -Force
    $SolutionData | Add-Member -MemberType NoteProperty -Name 'RuntimeValueRequirementsInputSignature' -Value $inputSignature -Force
    return $warning
}

function Get-SetupBranchMenuItem {
    <#
    .SYNOPSIS
        Creates selectable branch and environment rows for the guided setup menu.
    .DESCRIPTION
        Emits each configured branch followed by its DEV environment, BUILD validation
        and deployment targets, in that order, as indented menu entries with targets for
        focused editing. Each configured environment can have a nested Dataverse values
        item when selected solutions expose runtime-value requirements; missing runtime
        names appear on that item, but configured values are never displayed. A branch
        without DEV gets a selectable 'DEV: Not configured' row that opens the enable step. Each
        branch ends with an Add a deployment environment row, and the list ends with Add
        a branch mapping. ExistingDevEnvironment is
        discovery metadata and is used only when a record omits
        DevEnvironmentConfiguration, so a saved decision to have no DEV environment is
        not shown as configured. Deployment targets keep configured order.
    #>
    [CmdletBinding()]
    [OutputType([object[]])]
    param(
        [Parameter()][AllowNull()][object[]]$BranchStates,
        [Parameter()][AllowEmptyCollection()][object[]]$DataverseRuntimeValueRequirements = @()
    )

    $getMissingRuntimeValueNameCommand = Get-SetupCommandBinding -Name Get-SetupMissingDataverseRuntimeValueName
    $getOptionalObjectPropertyValueCommand = Get-SetupCommandBinding -Name Get-OptionalObjectPropertyValue
    $menuItems = @()
    $addRuntimeValueMenuItem = {
        param($EnvironmentConfiguration, $BranchName, $EnvironmentKind, $Requirements)
        if ($null -eq $EnvironmentConfiguration -or @($Requirements).Count -eq 0) {
            return $null
        }

        $missingNames = @(& $getMissingRuntimeValueNameCommand `
                -EnvironmentConfiguration $EnvironmentConfiguration `
                -Requirements $Requirements)
        $label = if ($missingNames.Count -gt 0) {
            "Environment values: action needed ($($missingNames.Count) missing: $($missingNames -join ', '))"
        }
        else {
            'Environment values: configured'
        }
        return [pscustomobject]@{
            Label = $label
            Depth = 3
            Icon = if ($missingNames.Count -gt 0) { 'warning' } else { 'runtimevalues' }
            Target = [pscustomobject]@{
                Kind = 'DataverseRuntimeValues'
                BranchName = $BranchName
                EnvironmentName = [string](& $getOptionalObjectPropertyValueCommand -InputObject $EnvironmentConfiguration -PropertyName 'ShortName')
                EnvironmentKind = $EnvironmentKind
            }
        }
    }.GetNewClosure()

    foreach ($branchState in @($BranchStates)) {
        if ($null -eq $branchState) {
            continue
        }

        $branchName = [string](Get-OptionalObjectPropertyValue -InputObject $branchState -PropertyName 'BranchName')
        if ([string]::IsNullOrWhiteSpace($branchName)) {
            continue
        }

        $menuItems += [pscustomobject]@{
            Label  = $branchName
            Depth  = 1
            Icon   = 'branch'
            Target = [pscustomobject]@{
                Kind       = 'Branch'
                BranchName = $branchName
            }
        }

        $devEnvironment = Get-BranchSetupDevEnvironment -BranchState $branchState
        if ($devEnvironment) {
            $devName = [string](Get-OptionalObjectPropertyValue -InputObject $devEnvironment -PropertyName 'ShortName')
            if ([string]::IsNullOrWhiteSpace($devName)) {
                $devName = [string](Get-OptionalObjectPropertyValue -InputObject $devEnvironment -PropertyName 'FriendlyName')
            }
            if ([string]::IsNullOrWhiteSpace($devName)) {
                $devName = 'Configured'
            }
            $devSummary = Get-SetupEnvironmentConfigurationSummary -EnvironmentConfiguration $devEnvironment
            $menuItems += [pscustomobject]@{
                Label  = "DEV: $devName - $devSummary"
                Depth  = 2
                Target = [pscustomobject]@{
                    Kind            = 'DevEnvironment'
                    BranchName      = $branchName
                    EnvironmentName = $devName
                }
            }
            $runtimeValueMenuItem = & $addRuntimeValueMenuItem $devEnvironment $branchName 'Dev' $DataverseRuntimeValueRequirements
            if ($null -ne $runtimeValueMenuItem) {
                $menuItems += $runtimeValueMenuItem
            }
        }
        else {
            # An empty target name opens the DEV editor's enable step.
            $menuItems += [pscustomobject]@{
                Label  = 'DEV: Not configured'
                Depth  = 2
                Target = [pscustomobject]@{
                    Kind            = 'DevEnvironment'
                    BranchName      = $branchName
                    EnvironmentName = ''
                }
            }
        }

        if ([bool](Get-OptionalObjectPropertyValue -InputObject $branchState -PropertyName 'BuildValidationEnabled')) {
            $buildValidationName = [string](Get-OptionalObjectPropertyValue -InputObject $branchState -PropertyName 'BuildValidationEnvironmentName')
            if ([string]::IsNullOrWhiteSpace($buildValidationName)) {
                $buildValidationEnvironment = Get-OptionalObjectPropertyValue -InputObject $branchState -PropertyName 'BuildValidationEnvironmentConfiguration'
                if (-not $buildValidationEnvironment) {
                    $buildValidationEnvironment = Get-OptionalObjectPropertyValue -InputObject $branchState -PropertyName 'ExistingBuildValidationEnvironment'
                }
                $buildValidationName = [string](Get-OptionalObjectPropertyValue -InputObject $buildValidationEnvironment -PropertyName 'ShortName')
            }
            if ([string]::IsNullOrWhiteSpace($buildValidationName)) {
                $buildValidationName = 'Configured'
            }
            $buildValidationEnvironment = Get-OptionalObjectPropertyValue -InputObject $branchState -PropertyName 'BuildValidationEnvironmentConfiguration'
            if (-not $buildValidationEnvironment) {
                $buildValidationEnvironment = Get-OptionalObjectPropertyValue -InputObject $branchState -PropertyName 'ExistingBuildValidationEnvironment'
            }
            $buildValidationSummary = Get-SetupEnvironmentConfigurationSummary `
                -EnvironmentConfiguration $buildValidationEnvironment `
                -IncludeBaseline `
                -BaselineRelease ([string](Get-OptionalObjectPropertyValue -InputObject $branchState -PropertyName 'BuildValidationBaselineRelease')) `
                -BaselineConfigured
            $menuItems += [pscustomobject]@{
                Label  = "BUILD validation: $buildValidationName - $buildValidationSummary"
                Depth  = 2
                Target = [pscustomobject]@{
                    Kind            = 'BuildValidation'
                    BranchName      = $branchName
                    EnvironmentName = $buildValidationName
                }
            }
            $runtimeValueMenuItem = & $addRuntimeValueMenuItem $buildValidationEnvironment $branchName 'BuildValidation' $DataverseRuntimeValueRequirements
            if ($null -ne $runtimeValueMenuItem) {
                $menuItems += $runtimeValueMenuItem
            }
        }
        else {
            # An empty target name opens the BUILD editor's enable prompt rather than the environment editor.
            $menuItems += [pscustomobject]@{
                Label  = 'BUILD validation: Disabled'
                Depth  = 2
                Target = [pscustomobject]@{
                    Kind            = 'BuildValidation'
                    BranchName      = $branchName
                    EnvironmentName = ''
                }
            }
        }

        # Deployment targets keep promotion order and follow the branch's DEV/BUILD rows.
        $deploymentEnvironments = Get-OptionalObjectPropertyValue -InputObject $branchState -PropertyName 'DeploymentEnvironments'
        if ($null -eq $deploymentEnvironments) {
            $deploymentEnvironments = Get-OptionalObjectPropertyValue -InputObject $branchState -PropertyName 'Environments'
        }
        $deploymentIndex = 0
        foreach ($environment in @($deploymentEnvironments)) {
            if ($null -eq $environment) {
                continue
            }

            $deploymentIndex++
            $environmentName = [string](Get-OptionalObjectPropertyValue -InputObject $environment -PropertyName 'ShortName')
            if ([string]::IsNullOrWhiteSpace($environmentName)) {
                $environmentName = [string](Get-OptionalObjectPropertyValue -InputObject $environment -PropertyName 'FriendlyName')
            }
            if ([string]::IsNullOrWhiteSpace($environmentName)) {
                $environmentName = "Environment $deploymentIndex"
            }
            $environmentSummary = Get-SetupEnvironmentConfigurationSummary -EnvironmentConfiguration $environment
            $menuItems += [pscustomobject]@{
                Label  = "Deployment: $environmentName - $environmentSummary"
                Depth  = 2
                Target = [pscustomobject]@{
                    Kind            = 'DeploymentEnvironment'
                    BranchName      = $branchName
                    EnvironmentName = $environmentName
                }
            }
            $runtimeValueMenuItem = & $addRuntimeValueMenuItem $environment $branchName 'Deployment' $DataverseRuntimeValueRequirements
            if ($null -ne $runtimeValueMenuItem) {
                $menuItems += $runtimeValueMenuItem
            }
        }

        $menuItems += [pscustomobject]@{
            Label  = 'Add a deployment environment'
            Depth  = 2
            Icon   = 'plus'
            Target = [pscustomobject]@{
                Kind       = 'AddDeploymentEnvironment'
                BranchName = $branchName
            }
        }
    }

    $menuItems += [pscustomobject]@{
        Label  = 'Add a branch mapping'
        Depth  = 1
        Icon   = 'plus'
        Target = [pscustomobject]@{
            Kind = 'AddBranch'
        }
    }

    return @($menuItems)
}

function Get-SetupDataverseRuntimeValueState {
    [CmdletBinding()]
    [OutputType([object])]
    param(
        [Parameter(Mandatory)][object]$EnvironmentConfiguration,
        [Parameter(Mandatory)][string]$RuntimeName
    )

    $values = Get-OptionalObjectPropertyValue -InputObject $EnvironmentConfiguration -PropertyName 'DataverseRuntimeValues'
    if ($values -isnot [System.Collections.IDictionary]) {
        return $null
    }

    foreach ($key in $values.Keys) {
        if ([string]$key -ieq $RuntimeName) {
            return $values[$key]
        }
    }
    return $null
}

function Update-SetupDataverseRuntimeValueState {
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'Low')]
    param(
        [Parameter(Mandatory)][object]$EnvironmentConfiguration,
        [Parameter(Mandatory)][string]$RuntimeName,
        [Parameter()][AllowNull()][AllowEmptyString()][string]$Value,
        [Parameter()][bool]$IsConfigured,
        [Parameter()][bool]$IsSensitive
    )

    if (-not $PSCmdlet.ShouldProcess($RuntimeName, 'Update Dataverse runtime value state')) {
        return
    }

    $values = Get-OptionalObjectPropertyValue -InputObject $EnvironmentConfiguration -PropertyName 'DataverseRuntimeValues'
    if ($values -isnot [System.Collections.IDictionary]) {
        $values = @{}
    }
    $values[$RuntimeName] = [pscustomobject]@{
        Value = $Value
        IsConfigured = $IsConfigured
        IsSensitive = $IsSensitive
    }
    $EnvironmentConfiguration | Add-Member -MemberType NoteProperty -Name 'DataverseRuntimeValues' -Value $values -Force
}

function Copy-SetupDataverseRuntimeValueState {
    [CmdletBinding()]
    [OutputType([object])]
    param(
        [Parameter(Mandatory)][object]$Source,
        [Parameter(Mandatory)][object]$Destination
    )

    $sourceUrl = [string](Get-OptionalObjectPropertyValue -InputObject $Source -PropertyName 'Url')
    $destinationUrl = [string](Get-OptionalObjectPropertyValue -InputObject $Destination -PropertyName 'Url')
    $runtimeValues = Get-OptionalObjectPropertyValue -InputObject $Source -PropertyName 'DataverseRuntimeValues'
    if (
        $sourceUrl -ieq $destinationUrl -and
        $runtimeValues -is [System.Collections.IDictionary]
    ) {
        $runtimeValuesCopy = @{}
        foreach ($runtimeName in $runtimeValues.Keys) {
            $state = $runtimeValues[$runtimeName]
            if ($null -eq $state) {
                continue
            }

            $value = Get-OptionalObjectPropertyValue -InputObject $state -PropertyName 'Value'
            $isSensitive = [bool](Get-OptionalObjectPropertyValue -InputObject $state -PropertyName 'IsSensitive')
            if ($isSensitive -and [string]::IsNullOrWhiteSpace([string]$value)) {
                continue
            }

            $runtimeValuesCopy[$runtimeName] = [pscustomobject]@{
                Value        = $value
                IsConfigured = [bool](Get-OptionalObjectPropertyValue -InputObject $state -PropertyName 'IsConfigured')
                IsSensitive  = $isSensitive
            }
        }
        $Destination | Add-Member -MemberType NoteProperty -Name 'DataverseRuntimeValues' -Value $runtimeValuesCopy -Force
    }

    return $Destination
}

function Get-SetupMissingDataverseRuntimeValueName {
    [CmdletBinding()]
    [OutputType([string[]])]
    param(
        [Parameter(Mandatory)][object]$EnvironmentConfiguration,
        [Parameter()][AllowEmptyCollection()][object[]]$Requirements = @()
    )

    return [string[]]@(
        foreach ($requirement in @($Requirements)) {
            if ([bool](Get-OptionalObjectPropertyValue -InputObject $requirement -PropertyName 'HasDefaultValue')) {
                continue
            }
            $runtimeName = [string](Get-OptionalObjectPropertyValue -InputObject $requirement -PropertyName 'RuntimeName')
            if ([string]::IsNullOrWhiteSpace($runtimeName)) {
                continue
            }
            $valueState = Get-SetupDataverseRuntimeValueState -EnvironmentConfiguration $EnvironmentConfiguration -RuntimeName $runtimeName
            if ($null -eq $valueState -or -not [bool](Get-OptionalObjectPropertyValue -InputObject $valueState -PropertyName 'IsConfigured')) {
                $runtimeName
            }
        }
    )
}

function Get-SetupDataverseRuntimeValueWarning {
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter()][AllowNull()][object[]]$BranchStates,
        [Parameter()][AllowEmptyCollection()][object[]]$Requirements = @(),
        [Parameter()][AllowEmptyCollection()][object[]]$Suppressions = @()
    )

    if (@($Requirements).Count -eq 0) {
        return ''
    }

    $environments = [System.Collections.Generic.List[object]]::new()
    foreach ($environment in @(Get-SetupBranchStateEnvironmentConfiguration -BranchStates $BranchStates)) {
        $shortName = [string](Get-OptionalObjectPropertyValue -InputObject $environment -PropertyName 'ShortName')
        if ([string]::IsNullOrWhiteSpace($shortName)) { continue }
        $configuredNames = [System.Collections.Generic.List[string]]::new()
        $values = Get-OptionalObjectPropertyValue -InputObject $environment -PropertyName 'DataverseRuntimeValues'
        if ($values -is [System.Collections.IDictionary]) {
            foreach ($runtimeName in @($values.Keys)) {
                $state = $values[$runtimeName]
                if ($null -ne $state -and [bool](Get-OptionalObjectPropertyValue -InputObject $state -PropertyName 'IsConfigured')) {
                    $configuredNames.Add([string]$runtimeName)
                }
            }
        }
        $environments.Add([pscustomobject]@{
                Name                   = $shortName
                ConfiguredRuntimeNames = @($configuredNames.ToArray())
            })
    }
    $diagnosticConfiguration = [ordered]@{ warningSuppressions = @($Suppressions) }
    $facts = @{
        RuntimeValueRequirementState = @{
            Requirements = @($Requirements)
            Environments = @($environments.ToArray())
        }
    }
    $findings = @(Get-AlmConfigurationDiagnostic -Configuration $diagnosticConfiguration -RepositoryRoot '.' -Facts $facts |
            Where-Object { $_.Code -eq 'ALM-032' })
    if ($findings.Count -eq 0) { return '' }
    return (@($findings | ForEach-Object { "[$($_.Code)] $([string]$_.Message)" }) -join ' ')
}
function Get-SetupDataverseRuntimeValueWriteSet {
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][object]$EnvironmentConfiguration,
        [Parameter()][AllowNull()][AllowEmptyCollection()][object[]]$RuntimeValueRequirements,
        [Parameter()][AllowEmptyCollection()][string[]]$PlaywrightAccounts = @(),
        [Parameter()][ValidateSet('Password', 'Certificate')][string]$PlaywrightAuthentication = 'Password'
    )

    $variables = @{}
    $secretVariables = @{}
    $variablesToDelete = @()
    $secretsToDelete = @()
    $sensitiveVariableNames = @()
    $playwrightRuntimeNames = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    $inactivePlaywrightRuntimeNames = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    $inactiveKinds = if ($PlaywrightAuthentication -eq 'Certificate') { @('password', 'totpSecret') } else { @('certificate', 'certificatePassword') }
    foreach ($account in @($PlaywrightAccounts)) {
        if ([string]::IsNullOrWhiteSpace([string]$account)) { continue }
        foreach ($kind in @('username', 'password', 'totpSecret', 'certificate', 'certificatePassword')) {
            [void]$playwrightRuntimeNames.Add((Get-SetupPlaywrightAccountRuntimeName -Account $account -Kind $kind))
        }
        foreach ($kind in $inactiveKinds) {
            [void]$inactivePlaywrightRuntimeNames.Add((Get-SetupPlaywrightAccountRuntimeName -Account $account -Kind $kind))
        }
    }
    if ($playwrightRuntimeNames.Count -gt 0) {
        # The DEV test workflow resolves the application URL from the same provider
        # storage as the account values, including Azure DevOps variable groups.
        $environmentUrl = [string](Get-OptionalObjectPropertyValue -InputObject $EnvironmentConfiguration -PropertyName 'Url')
        if (-not [string]::IsNullOrWhiteSpace($environmentUrl)) {
            $variables['DATAVERSE_URL'] = $environmentUrl
        }
    }
    $filterToRequirements = $PSBoundParameters.ContainsKey('RuntimeValueRequirements')
    $requiredRuntimeNames = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    if ($filterToRequirements) {
        foreach ($requirement in @($RuntimeValueRequirements)) {
            $requiredRuntimeName = [string](Get-OptionalObjectPropertyValue -InputObject $requirement -PropertyName 'RuntimeName')
            if (-not [string]::IsNullOrWhiteSpace($requiredRuntimeName)) {
                [void]$requiredRuntimeNames.Add($requiredRuntimeName)
            }
        }
    }

    $values = Get-OptionalObjectPropertyValue -InputObject $EnvironmentConfiguration -PropertyName 'DataverseRuntimeValues'
    if ($values -is [System.Collections.IDictionary]) {
        foreach ($runtimeName in $values.Keys) {
            $runtimeNameString = [string]$runtimeName
            $state = $values[$runtimeName]
            $isSensitive = [bool](Get-OptionalObjectPropertyValue -InputObject $state -PropertyName 'IsSensitive')
            $isConfigured = [bool](Get-OptionalObjectPropertyValue -InputObject $state -PropertyName 'IsConfigured')
            if ($isSensitive) {
                $sensitiveVariableNames += $runtimeNameString
            }
            $isPlaywrightValue = $playwrightRuntimeNames.Contains($runtimeNameString)
            if ($isPlaywrightValue -and $inactivePlaywrightRuntimeNames.Contains($runtimeNameString)) {
                # Switching authentication method must remove credentials the new
                # method will never read, even when they were configured earlier.
                if ($isSensitive) {
                    $secretsToDelete += $runtimeNameString
                }
                else {
                    $variablesToDelete += $runtimeNameString
                }
                continue
            }
            if ($filterToRequirements -and -not $requiredRuntimeNames.Contains($runtimeNameString) -and -not $isPlaywrightValue) {
                $variablesToDelete += $runtimeNameString
                if ($isSensitive) {
                    $secretsToDelete += $runtimeNameString
                }
                continue
            }
            if (-not $isConfigured) {
                # Missing test-account values must not erase provider secrets that
                # were configured outside this run. The runner reports them instead.
                if (-not $isPlaywrightValue) {
                    $variablesToDelete += $runtimeNameString
                }
                continue
            }
            $value = Get-OptionalObjectPropertyValue -InputObject $state -PropertyName 'Value'
            if ($isSensitive) {
                if ($null -ne $value -and -not [string]::IsNullOrWhiteSpace([string]$value)) {
                    $secretVariables[$runtimeNameString] = [string]$value
                }
            }
            elseif ($null -ne $value) {
                $variables[$runtimeNameString] = [string]$value
            }
        }
    }

    return [pscustomobject]@{
        Variables = $variables
        SecretVariables = $secretVariables
        VariablesToDelete = @($variablesToDelete | Sort-Object -Unique)
        SecretsToDelete = @($secretsToDelete | Sort-Object -Unique)
        SensitiveVariableNames = @($sensitiveVariableNames | Sort-Object -Unique)
    }
}

function Get-SetupDataverseSecretVariableName {
    [CmdletBinding()]
    [OutputType([string[]])]
    param([Parameter()][AllowEmptyCollection()][object[]]$Requirements = @())

    return [string[]]@(
        @($Requirements |
            Where-Object {
                [bool](Get-OptionalObjectPropertyValue -InputObject $_ -PropertyName 'IsSensitive') -or
                [bool](Get-OptionalObjectPropertyValue -InputObject $_ -PropertyName 'PassAsSecret')
            } |
            ForEach-Object { [string](Get-OptionalObjectPropertyValue -InputObject $_ -PropertyName 'RuntimeName') } |
            Where-Object { -not [string]::IsNullOrWhiteSpace($_) }) |
            Sort-Object -Unique
    )
}

function Invoke-SetupDataverseRuntimeValueEditor {
    <#
    .SYNOPSIS
        Edits selected solutions' values for one deployment environment.
    .DESCRIPTION
        Values remain in the provider's environment or variable group, not
        alm-config.psd1. Existing sensitive values are represented only by presence
        metadata and can be retained or replaced; their contents are never displayed.
        Non-sensitive entries show definition hints, Learn more links and validation
        summaries, and reject values that break the definition's rules before saving.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][object]$EnvironmentConfiguration,
        [Parameter()][AllowEmptyCollection()][object[]]$Requirements = @(),
        [Parameter()][string]$HelpDocRelativePath = 'docs/setup/dataverse-runtime-values.md',
        [Parameter()][string]$HelpRef
    )

    if (@($Requirements).Count -eq 0) {
        Write-Host 'Select solutions or configure CMR apps first so setup can identify their environment values.' -ForegroundColor Yellow
        return
    }

    while ($true) {
        $itemRequirements = @()
        $items = @(
            foreach ($requirement in @($Requirements)) {
                $runtimeName = [string](Get-OptionalObjectPropertyValue -InputObject $requirement -PropertyName 'RuntimeName')
                if ([string]::IsNullOrWhiteSpace($runtimeName)) {
                    continue
                }
                $itemRequirements += $requirement
                $state = Get-SetupDataverseRuntimeValueState -EnvironmentConfiguration $EnvironmentConfiguration -RuntimeName $runtimeName
                $stateIsSensitive = $null -ne $state -and [bool](Get-OptionalObjectPropertyValue -InputObject $state -PropertyName 'IsSensitive')
                $status = if ($null -ne $state -and [bool](Get-OptionalObjectPropertyValue -InputObject $state -PropertyName 'IsConfigured')) {
                    if ($stateIsSensitive -or [bool](Get-OptionalObjectPropertyValue -InputObject $requirement -PropertyName 'IsSensitive')) { 'secret configured' } else { 'configured' }
                }
                else {
                    'missing'
                }
                "$($requirement.Kind): $($requirement.DisplayName) ($runtimeName) - $status"
            }
        )
        $items += 'Done'
        $selection = Select-FromMenu `
            -Title "Environment values for '$($EnvironmentConfiguration.ShortName)'" `
            -Items $items `
            -ActionItems @('Done') `
            -ActionSectionTitle '---' `
            -PreserveExistingContent `
            -PromptGuidanceLines @(
                'Values are saved to this provider environment or variable group, never to alm-config.psd1.'
                'Required Dataverse and CMR values that are missing remain listed in the setup warning until configured.'
            ) `
            -PromptGuidanceDocRelativePath $HelpDocRelativePath `
            -PromptGuidanceRef $HelpRef
        if ($null -eq $selection -or $selection -eq $items.Count - 1) {
            return
        }

        $requirement = $itemRequirements[$selection]
        $runtimeName = [string]$requirement.RuntimeName
        $state = Get-SetupDataverseRuntimeValueState -EnvironmentConfiguration $EnvironmentConfiguration -RuntimeName $runtimeName
        $isSensitive = if ($null -ne $state -and [bool](Get-OptionalObjectPropertyValue -InputObject $state -PropertyName 'IsSensitive')) {
            $true
        }
        else {
            [bool]$requirement.IsSensitive
        }
        $currentValue = [string](Get-OptionalObjectPropertyValue -InputObject $state -PropertyName 'Value')

        if ($isSensitive) {
            if ($null -ne $state -and [bool](Get-OptionalObjectPropertyValue -InputObject $state -PropertyName 'IsConfigured')) {
                $replaceSecret = Read-YesNo `
                    -Prompt "Replace the configured secret for '$($requirement.DisplayName)'?" `
                    -DefaultNo `
                    -PromptGuidanceLines @('The existing secret cannot be displayed. Choose No to keep it unchanged.') `
                    -PromptGuidanceDocRelativePath $HelpDocRelativePath `
                    -PromptGuidanceRef $HelpRef
                if (-not $replaceSecret) {
                    continue
                }
            }
            $value = Read-SecretText `
                -Prompt "Enter the sensitive value for '$($requirement.DisplayName)'" `
                -PromptGuidanceLines @('This value is masked and saved as a provider secret.') `
                -PromptGuidanceDocRelativePath $HelpDocRelativePath `
                -PromptGuidanceRef $HelpRef
            Update-SetupDataverseRuntimeValueState -EnvironmentConfiguration $EnvironmentConfiguration -RuntimeName $runtimeName -Value $value -IsConfigured:$true -IsSensitive:$true
        }
        else {
            $definitionMetadata = Get-OptionalObjectPropertyValue -InputObject $requirement -PropertyName 'DefinitionMetadata'
            if ($null -eq $definitionMetadata) {
                $definitionMetadata = Get-AlmEnvironmentVariableDefinitionMetadata -Definition @{
                    schemaname         = [string](Get-OptionalObjectPropertyValue -InputObject $requirement -PropertyName 'Name')
                    isrequired         = [bool](Get-OptionalObjectPropertyValue -InputObject $requirement -PropertyName 'IsRequired')
                    hint               = [string](Get-OptionalObjectPropertyValue -InputObject $requirement -PropertyName 'Hint')
                    learnmoreurl       = [string](Get-OptionalObjectPropertyValue -InputObject $requirement -PropertyName 'LearnMoreUrl')
                    inputcontrolconfig = [string](Get-OptionalObjectPropertyValue -InputObject $requirement -PropertyName 'InputControlConfig')
                }
            }
            $guidanceLines = [System.Collections.Generic.List[string]]::new()
            $guidanceLines.Add('Enter the value for this target environment. Leave empty to remove this override and use the solution default.')
            if ([bool]$definitionMetadata.IsRequired -or -not [bool](Get-OptionalObjectPropertyValue -InputObject $requirement -PropertyName 'HasDefaultValue')) {
                $guidanceLines.Add('This value is required for the solution to run in the target environment.')
            }
            if (-not [string]::IsNullOrWhiteSpace([string]$definitionMetadata.Hint)) {
                $guidanceLines.Add("Hint or example: $([string]$definitionMetadata.Hint)")
            }
            if (-not [string]::IsNullOrWhiteSpace([string]$definitionMetadata.LearnMoreUrl)) {
                $guidanceLines.Add("Learn more: $([string]$definitionMetadata.LearnMoreUrl)")
            }
            $validationSummary = Get-AlmEnvironmentVariableValidationSummary -Definition $definitionMetadata
            if (-not [string]::IsNullOrWhiteSpace($validationSummary)) {
                $guidanceLines.Add("Validation: $validationSummary")
            }
            while ($true) {
                $value = Read-TextWithDefault `
                    -Prompt "Value for '$($requirement.DisplayName)' ($runtimeName)" `
                    -DefaultValue $currentValue `
                    -AllowEmpty `
                    -PromptGuidanceLines @($guidanceLines.ToArray()) `
                    -PromptGuidanceDocRelativePath $HelpDocRelativePath `
                    -PromptGuidanceRef $HelpRef
                if ($null -eq $value) {
                    Request-SetupWizardBack
                    break
                }
                if (-not [string]::IsNullOrWhiteSpace($value)) {
                    $validation = Test-AlmEnvironmentVariableValue -Definition $definitionMetadata -Value ([string]$value) -Name $runtimeName
                    if ($validation.Status -eq 'Invalid') {
                        Write-Host "Value not accepted: $($validation.Message)" -ForegroundColor Red
                        continue
                    }
                    if ($validation.Status -eq 'Unassessable') {
                        Write-Host "The value could not be validated against the solution metadata: $($validation.Reason) It will be validated again during deployment." -ForegroundColor Yellow
                    }
                }
                break
            }
            if ($null -eq $value) { continue }
            $isConfigured = -not [string]::IsNullOrWhiteSpace($value)
            Update-SetupDataverseRuntimeValueState `
                -EnvironmentConfiguration $EnvironmentConfiguration `
                -RuntimeName $runtimeName `
                -Value $value `
                -IsConfigured:$isConfigured `
                -IsSensitive:$false
        }
    }
}

function Get-SetupSinglePublishPlanSummary {
    <#
    .SYNOPSIS
        Formats the single repository publication plan for a guided setup menu.
    .DESCRIPTION
        Setup publishes generated files for every configured branch in one change on
        the selected target branch. Returns 'Not configured' when no plan exists.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter()][AllowNull()][object]$PublishPlan
    )

    if ($null -eq $PublishPlan) {
        return 'Not configured'
    }

    $targetBranch = [string](Get-OptionalObjectPropertyValue -InputObject $PublishPlan -PropertyName 'TargetBranch')
    $mode = [string](Get-OptionalObjectPropertyValue -InputObject $PublishPlan -PropertyName 'Mode')
    if ($mode -eq 'PullRequest') {
        $sourceBranch = [string](Get-OptionalObjectPropertyValue -InputObject $PublishPlan -PropertyName 'BranchName')
        if ([string]::IsNullOrWhiteSpace($sourceBranch)) {
            return "Open or update a pull request from the setup branch into '$targetBranch' for all configured branches"
        }
        return "Open or update a pull request from '$sourceBranch' into '$targetBranch' for all configured branches"
    }

    if ($mode -in @('Direct', 'DirectCommit')) {
        return "Directly commit all configured branch changes to '$targetBranch'"
    }

    if ([string]::IsNullOrWhiteSpace($targetBranch)) {
        return 'Not configured'
    }
    return "$targetBranch`: not configured"
}

function Get-SetupSolutionMenuSummary {
    <#
    .SYNOPSIS
        Formats selected solution names for a guided setup menu.
    .DESCRIPTION
        Shows the source branch and at most three configured solution names. A null
        selection means solution setup has not run; an empty list is a valid selection.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter()][AllowNull()][object]$SolutionData,
        [Parameter()][string]$SourceBranch
    )

    if ($null -eq $SolutionData) {
        return 'Not configured'
    }

    $solutionNames = @()
    foreach ($solution in @(Get-OptionalObjectPropertyValue -InputObject $SolutionData -PropertyName 'Solutions')) {
        if ($null -eq $solution) {
            continue
        }

        $solutionName = [string](Get-OptionalObjectPropertyValue -InputObject $solution -PropertyName 'name')
        if ([string]::IsNullOrWhiteSpace($solutionName)) {
            $solutionName = [string](Get-OptionalObjectPropertyValue -InputObject $solution -PropertyName 'UniqueName')
        }
        if ([string]::IsNullOrWhiteSpace($solutionName)) {
            $solutionName = [string](Get-OptionalObjectPropertyValue -InputObject $solution -PropertyName 'uniquename')
        }
        if ([string]::IsNullOrWhiteSpace($solutionName)) {
            $solutionName = [string](Get-OptionalObjectPropertyValue -InputObject $solution -PropertyName 'FriendlyName')
        }
        if ([string]::IsNullOrWhiteSpace($solutionName) -and $solution -is [string]) {
            $solutionName = $solution
        }
        if (-not [string]::IsNullOrWhiteSpace($solutionName)) {
            $solutionNames += $solutionName
        }
    }

    $solutionSummary = if ($solutionNames.Count -eq 0) {
        'No solutions selected'
    }
    else {
        $visibleNames = @($solutionNames | Select-Object -First 3)
        if ($solutionNames.Count -gt $visibleNames.Count) {
            $visibleNames += "+$($solutionNames.Count - $visibleNames.Count)"
        }
        $visibleNames -join ', '
    }

    if (-not [string]::IsNullOrWhiteSpace($SourceBranch)) {
        $solutionSummary = '{0}: {1}' -f $SourceBranch, $solutionSummary
    }
    if ($solutionSummary.Length -gt 100) {
        $solutionSummary = $solutionSummary.Substring(0, 97).TrimEnd() + '...'
    }
    return $solutionSummary
}

function Get-SetupSolutionMenuItems {
    <#
    .SYNOPSIS
        Creates selectable entries for selected solutions and adding another solution.
    .DESCRIPTION
        Lists each configured solution in dependency order with a compact summary of
        settings that differ from the defaults, and always appends an Add solution
        entry. Selecting a solution opens its move, remove and advanced settings menu;
        the Add entry starts the ordered solution editor at its add action.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Returns selectable menu items for the configured solutions collection.')]
    [CmdletBinding()]
    [OutputType([object[]])]
    param(
        [Parameter()][AllowNull()][object]$SolutionData
    )

    $menuItems = @()
    foreach ($solution in @(Get-OptionalObjectPropertyValue -InputObject $SolutionData -PropertyName 'Solutions')) {
        if ($null -eq $solution) {
            continue
        }

        $solutionName = Get-SetupSolutionIdentity -Solution $solution
        if ([string]::IsNullOrWhiteSpace($solutionName)) {
            continue
        }

        $summary = Get-SetupSolutionAdvancedSettingsSummary -Entry $solution -Compact
        $label = Get-SetupSolutionLabel -Solution $solution
        if (-not [string]::IsNullOrWhiteSpace($summary)) {
            $label = "$label - $summary"
        }
        $menuItems += [pscustomobject]@{
            Label  = $label
            Depth  = 1
            Icon   = 'solution'
            Target = [pscustomobject]@{
                Kind         = 'Solution'
                SolutionName = $solutionName
            }
        }
    }

    $menuItems += [pscustomobject]@{
        Label  = 'Add solution'
        Depth  = 1
        Icon   = 'plus'
        Target = [pscustomobject]@{
            Kind = 'AddSolution'
        }
    }
    return @($menuItems)
}
