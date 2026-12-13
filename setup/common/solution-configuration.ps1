function Get-SetupSolutionIdentity {
    <#
    .SYNOPSIS
        Returns the unique name that identifies a solution record or configuration entry.
    .DESCRIPTION
        Dataverse discovery records expose uniquename, while alm-config.psd1 entries
        expose name. Both shapes reach the shared solution editors, so matching must
        accept either spelling and prefer the unique name when both exist.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][AllowNull()]$Solution)

    foreach ($propertyName in @('uniquename', 'UniqueName', 'name')) {
        $value = [string](Get-OptionalObjectPropertyValue -InputObject $Solution -PropertyName $propertyName)
        if (-not [string]::IsNullOrWhiteSpace($value)) {
            return $value
        }
    }
    if ($Solution -is [string]) {
        return $Solution
    }
    return ''
}

function Get-SetupSolutionLabel {
    <#
    .SYNOPSIS
        Formats one solution as a stable menu and prompt label.
    .DESCRIPTION
        Includes the friendly name only when it differs from the unique name, so each
        row stays readable without hiding the identifier used in alm-config.psd1.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][AllowNull()]$Solution)

    $uniqueName = Get-SetupSolutionIdentity -Solution $Solution
    $friendlyName = ''
    foreach ($propertyName in @('friendlyname', 'FriendlyName', '_friendlyName')) {
        $value = [string](Get-OptionalObjectPropertyValue -InputObject $Solution -PropertyName $propertyName)
        if (-not [string]::IsNullOrWhiteSpace($value)) {
            $friendlyName = $value
            break
        }
    }
    if ([string]::IsNullOrWhiteSpace($friendlyName) -or $friendlyName -ceq $uniqueName) {
        return $uniqueName
    }
    return "$friendlyName ($uniqueName)"
}

function Get-SetupSolutionCheckOverrideText {
    <#
    .SYNOPSIS
        Returns a compact label for one solution's checker overrides.
    .DESCRIPTION
        Only explicitly configured keys appear. No keys reports default, so the label
        stays compatible with the single enabled override introduced earlier. Other
        keys use the same names as the checker editor, and arrays report their count
        rather than their contents so menu rows stay readable.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter()][AllowNull()]$SolutionCheck)

    $settings = Get-SolutionCheckerExplicitSettings -SolutionCheck $SolutionCheck
    if ($settings.Count -eq 0) {
        return 'default'
    }

    $parts = @()
    foreach ($key in @($settings.Keys)) {
        $value = $settings[$key]
        switch ($key) {
            'enabled' { $parts += $(if ([bool]$value) { 'enabled' } else { 'disabled' }) }
            'geo' { $parts += ('geo: {0}' -f $value) }
            'failThreshold' { $parts += ('threshold: {0}' -f $value) }
            'ruleSet' { $parts += ('rule set: {0}' -f $value) }
            'excludedFiles' { $parts += ('excluded files: {0}' -f (Format-SolutionCheckerSettingValue -Name $key -Value $value)) }
            'ruleLevelOverride' { $parts += ('rule overrides: {0}' -f (Format-SolutionCheckerSettingValue -Name $key -Value $value)) }
            'maxParallel' { $parts += ('max parallel: {0}' -f $value) }
        }
    }
    return $parts -join '; '
}

function Get-SetupSolutionAdvancedSettingsSummary {
    <#
    .SYNOPSIS
        Summarises the editable advanced settings for one solution entry.
    .DESCRIPTION
        Returns a stable text used by the setup map subitem and the managed solution
        table. A null or partial entry reports the values that deployment would use by
        default. Compact mode omits defaults and zero counts so a menu item only shows
        settings that differ from the deployment defaults.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter()][AllowNull()]$Entry,
        [Parameter()][switch]$Compact
    )

    $deployUnmanaged = [bool](Get-OptionalObjectPropertyValue -InputObject $Entry -PropertyName 'deployUnmanaged')
    $serviceAccountKey = [string](Get-OptionalObjectPropertyValue -InputObject $Entry -PropertyName 'serviceAccountUpnConfigKey')
    $codeApps = @((Get-OptionalObjectPropertyValue -InputObject $Entry -PropertyName 'codeApps') |
            Where-Object { -not [string]::IsNullOrWhiteSpace([string]$_) })
    $codeSites = @((Get-OptionalObjectPropertyValue -InputObject $Entry -PropertyName 'codeSites') |
            Where-Object { -not [string]::IsNullOrWhiteSpace([string]$_) })
    $publishMethod = [string](Get-OptionalObjectPropertyValue -InputObject $Entry -PropertyName 'codeAppPublishMethod')
    if ([string]::IsNullOrWhiteSpace($publishMethod)) {
        $publishMethod = 'solution'
    }
    $checkText = Get-SetupSolutionCheckOverrideText -SolutionCheck (Get-OptionalObjectPropertyValue -InputObject $Entry -PropertyName 'solutionCheck')

    if ($Compact) {
        $parts = @()
        if ($deployUnmanaged) {
            $parts += 'unmanaged'
        }
        if (-not [string]::IsNullOrWhiteSpace($serviceAccountKey)) {
            $parts += "service account: $serviceAccountKey"
        }
        if ($codeApps.Count -gt 0) {
            $parts += "code apps: $($codeApps.Count)"
        }
        if ($codeSites.Count -gt 0) {
            $parts += "code sites: $($codeSites.Count)"
        }
        if ($publishMethod -ne 'solution') {
            $parts += "publish: $publishMethod"
        }
        if ($checkText -ne 'default') {
            $parts += "check: $checkText"
        }
        return $parts -join '; '
    }

    return @(
        $(if ($deployUnmanaged) { 'unmanaged' } else { 'managed' })
        "service account: $(if ([string]::IsNullOrWhiteSpace($serviceAccountKey)) { 'default' } else { $serviceAccountKey })"
        "code apps: $($codeApps.Count)"
        "code sites: $($codeSites.Count)"
        "publish: $publishMethod"
        "check: $checkText"
    ) -join '; '
}

function Get-SetupSolutionAdvancedSettingsSummaryForSolution {
    <#
    .SYNOPSIS
        Summarises advanced settings for one solution in an editable settings map.
    .DESCRIPTION
        Looks up the solution case-insensitively. A solution that has no entry yet
        reports the deployment defaults so the manage-solutions table remains stable
        before the advanced editor creates an entry.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter()][AllowNull()][System.Collections.IDictionary]$SolutionSettings,
        [Parameter(Mandatory)][string]$SolutionName
    )

    $entry = $null
    if ($null -ne $SolutionSettings) {
        foreach ($key in @($SolutionSettings.Keys)) {
            if ([string]$key -ieq $SolutionName) {
                $entry = $SolutionSettings[$key]
                break
            }
        }
    }
    return Get-SetupSolutionAdvancedSettingsSummary -Entry $entry
}

function Get-SetupSolutionAdvancedSettingsMenuItems {
    <#
    .SYNOPSIS
        Formats the advanced settings menu with the current value of every setting.
    .DESCRIPTION
        Each label carries the current value for its read-only form row. The caller maps
        the returned positions to actions.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Returns menu item labels for the advanced solution settings collection.')]
    [CmdletBinding()]
    [OutputType([object[]])]
    param([Parameter()][AllowNull()]$Entry)

    $deployUnmanaged = [bool](Get-OptionalObjectPropertyValue -InputObject $Entry -PropertyName 'deployUnmanaged')
    $serviceAccountKey = [string](Get-OptionalObjectPropertyValue -InputObject $Entry -PropertyName 'serviceAccountUpnConfigKey')
    $codeApps = @((Get-OptionalObjectPropertyValue -InputObject $Entry -PropertyName 'codeApps') |
            Where-Object { -not [string]::IsNullOrWhiteSpace([string]$_) })
    $codeSites = @((Get-OptionalObjectPropertyValue -InputObject $Entry -PropertyName 'codeSites') |
            Where-Object { -not [string]::IsNullOrWhiteSpace([string]$_) })
    $publishMethod = [string](Get-OptionalObjectPropertyValue -InputObject $Entry -PropertyName 'codeAppPublishMethod')
    if ([string]::IsNullOrWhiteSpace($publishMethod)) {
        $publishMethod = 'solution'
    }
    $checkText = Get-SetupSolutionCheckOverrideText -SolutionCheck (Get-OptionalObjectPropertyValue -InputObject $Entry -PropertyName 'solutionCheck')

    return @(
        "Deploy unmanaged package: $(if ($deployUnmanaged) { 'true' } else { 'false' })"
        "Service account config key: $(if ([string]::IsNullOrWhiteSpace($serviceAccountKey)) { 'default' } else { $serviceAccountKey })"
        "Code app paths: $(if ($codeApps.Count -eq 0) { 'none' } else { $codeApps -join ', ' })"
        "Code app publish method: $publishMethod"
        "Code site paths: $(if ($codeSites.Count -eq 0) { 'none' } else { $codeSites -join ', ' })"
        "Solution check override: $checkText"
    )
}

function Select-OrderedSolution {
    <#
    .SYNOPSIS
        Edits an ordered selection while retaining the supplied solution objects.
    .DESCRIPTION
        Objects need friendlyname and uniquename; configuration entries with only name
        are also accepted. Adds exclude already-selected identities; initial selections
        are accepted as supplied. Moves are manual, not dependency resolution.
        InitialAction can start at the add action so a solution step subitem opens the
        add picker directly. InitialSolutionName opens that solution's action menu, so a
        solution subitem lands on move, remove and advanced settings. SolutionSettings
        maps unique names to editable alm-config.psd1 entries and is updated in place by
        the advanced settings editor; RepositoryRoot validates Code App project paths.
        Done or a null management selection returns the current objects in order; a
        wizard back exception still propagates.
    #>
    [CmdletBinding()]
    [OutputType([object[]])]
    param(
        [Parameter(Mandatory)][array]$AvailableSolutions,
        [Parameter()][array]$InitiallySelectedSolutions,
        [Parameter()][ValidateSet('', 'Add')][string]$InitialAction = '',
        [Parameter()][string]$InitialSolutionName,
        [Parameter()][System.Collections.IDictionary]$SolutionSettings,
        [Parameter()][string]$RepositoryRoot,
        [Parameter()][string]$HelpDocRelativePath = 'docs/config/alm-config.md',
        [Parameter()][string]$HelpRef
    )

    $selectedSolutions = @()
    if ($InitiallySelectedSolutions) {
        $selectedSolutions += @($InitiallySelectedSolutions)
    }

    $pendingAction = $InitialAction
    $pendingSolutionName = $InitialSolutionName
    if (-not [string]::IsNullOrWhiteSpace($pendingSolutionName)) {
        $initialSolutionIndex = -1
        for ($selectedIndex = 0; $selectedIndex -lt $selectedSolutions.Count; $selectedIndex++) {
            if ((Get-SetupSolutionIdentity -Solution $selectedSolutions[$selectedIndex]) -ieq $pendingSolutionName) {
                $initialSolutionIndex = $selectedIndex
                break
            }
        }
        if ($initialSolutionIndex -lt 0) {
            Write-Host "Solution '$pendingSolutionName' is no longer in the selected solutions. Choose it from the list or add it again." -ForegroundColor Yellow
        }
        else {
            $actionResult = Invoke-SetupSolutionActions `
                -Solutions $selectedSolutions `
                -SolutionIndex $initialSolutionIndex `
                -SolutionSettings $SolutionSettings `
                -RepositoryRoot $RepositoryRoot `
                -HelpDocRelativePath $HelpDocRelativePath `
                -HelpRef $HelpRef
            return @($actionResult.Solutions)
        }
        $pendingSolutionName = ''
    }

    while ($true) {
        Write-Section `
            -Message 'Configure solution order' `
            -GuidanceLines @(
                'Select the solution(s) you want to manage in this repo.',
                'Order is important. If solution A depends on solution B, then B should be earlier in the list than A. This ensures that deployment processes them in the correct sequence.'
            ) `
            -GuidanceDocRelativePath 'docs/config/alm-config.md'

        $menuItems = [System.Collections.Generic.List[string]]::new()
        $menuActions = [System.Collections.Generic.List[object]]::new()
        $menuSections = [System.Collections.Generic.List[object]]::new()
        $solutionRows = [System.Collections.Generic.List[object]]::new()
        $menuItems.Add('Add a solution')
        $menuActions.Add([pscustomobject]@{ Kind = 'Add' })
        $menuSections.Add([pscustomobject]@{ Title = 'Add'; StartIndex = 0; ItemCount = 1; IsAction = $true })
        $solutionStartIndex = $menuItems.Count
        for ($solutionIndex = 0; $solutionIndex -lt $selectedSolutions.Count; $solutionIndex++) {
            $solution = $selectedSolutions[$solutionIndex]
            $solutionName = Get-SetupSolutionIdentity -Solution $solution
            $solutionLabel = Get-SetupSolutionLabel -Solution $solution
            $summaryText = Get-SetupSolutionAdvancedSettingsSummaryForSolution -SolutionSettings $SolutionSettings -SolutionName $solutionName
            $menuItems.Add("$($solutionIndex + 1). $solutionLabel - $summaryText")
            $menuActions.Add([pscustomobject]@{ Kind = 'Solution'; Index = $solutionIndex })
            $solutionRows.Add([pscustomobject]@{
                    Cells   = @([string]($solutionIndex + 1), $solutionLabel, $summaryText)
                    Actions = @(
                        [pscustomobject]@{ Name = 'Remove' }
                        [pscustomobject]@{ Name = 'MoveUp'; Disabled = ($solutionIndex -eq 0) }
                        [pscustomobject]@{ Name = 'MoveDown'; Disabled = ($solutionIndex -eq ($selectedSolutions.Count - 1)) }
                    )
                })
        }
        if ($solutionRows.Count -gt 0) {
            $menuSections.Add([pscustomobject]@{
                    Title      = 'Selected solutions (dependency order)'
                    StartIndex = $solutionStartIndex
                    ItemCount  = $solutionRows.Count
                    Columns    = @('#', 'Solution', 'Advanced settings')
                    Rows       = $solutionRows.ToArray()
                })
        }
        $moreOptionsStartIndex = $menuItems.Count
        if ($selectedSolutions.Count -gt 0) {
            $menuItems.Add('Clear list')
            $menuActions.Add([pscustomobject]@{ Kind = 'Clear' })
        }
        $menuItems.Add('Done')
        $menuActions.Add([pscustomobject]@{ Kind = 'Done' })
        $menuSections.Add([pscustomobject]@{
                Title      = 'More options'
                StartIndex = $moreOptionsStartIndex
                ItemCount  = $menuItems.Count - $moreOptionsStartIndex
                IsAction   = $true
            })

        if ($pendingAction -eq 'Add') {
            $selection = 0
            $pendingAction = ''
        }
        else {
            $selection = Select-FromMenu `
                -Title 'Manage solutions' `
                -Items $menuItems.ToArray() `
                -MenuSections $menuSections.ToArray() `
                -PromptGuidanceLines @(
                    'Select a solution to move it, remove it or open its advanced settings.'
                ) `
                -PromptGuidanceDocRelativePath $HelpDocRelativePath `
                -PromptGuidanceRef $HelpRef `
                -PreserveExistingContent
        }

        if ($null -eq $selection) {
            return @($selectedSolutions)
        }

        $rowAction = Get-SetupMenuRowAction -Selection $selection
        if ($null -ne $rowAction) {
            $selectedAction = $menuActions[$rowAction.Index]
            if ($selectedAction.Kind -ne 'Solution') {
                throw 'A solution table action did not target a selected solution.'
            }
            $selectedSolutionIndex = [int]$selectedAction.Index
            if ($rowAction.Action -eq 'Remove') {
                if (Read-YesNo -Prompt "Remove solution '$(Get-SetupSolutionLabel -Solution $selectedSolutions[$selectedSolutionIndex])'?" -DefaultNo) {
                    $selectedSolutions = @(
                        for ($solutionIndex = 0; $solutionIndex -lt $selectedSolutions.Count; $solutionIndex++) {
                            if ($solutionIndex -ne $selectedSolutionIndex) { $selectedSolutions[$solutionIndex] }
                        }
                    )
                }
            }
            else {
                $targetIndex = if ($rowAction.Action -eq 'MoveUp') { $selectedSolutionIndex - 1 } else { $selectedSolutionIndex + 1 }
                if ($targetIndex -ge 0 -and $targetIndex -lt $selectedSolutions.Count) {
                    $movingSolution = $selectedSolutions[$selectedSolutionIndex]
                    $selectedSolutions[$selectedSolutionIndex] = $selectedSolutions[$targetIndex]
                    $selectedSolutions[$targetIndex] = $movingSolution
                }
            }
            continue
        }

        $selectedAction = $menuActions[$selection]
        if ($selectedAction.Kind -eq 'Solution') {
            $selectedSolutionIndex = [int]$selectedAction.Index
            $actionResult = Invoke-SetupSolutionActions `
                -Solutions $selectedSolutions `
                -SolutionIndex $selectedSolutionIndex `
                -SolutionSettings $SolutionSettings `
                -RepositoryRoot $RepositoryRoot `
                -HelpDocRelativePath $HelpDocRelativePath `
                -HelpRef $HelpRef
            $selectedSolutions = @($actionResult.Solutions)
            continue
        }

        switch ($selectedAction.Kind) {
            'Add' {
                $available = @($AvailableSolutions | Where-Object {
                    $uniqueName = Get-SetupSolutionIdentity -Solution $_
                    -not ($selectedSolutions | Where-Object { (Get-SetupSolutionIdentity -Solution $_) -ieq $uniqueName })
                })

                if ($available.Count -eq 0) {
                    Write-Host 'All available solutions are already selected.' -ForegroundColor Yellow
                    continue
                }

                $solMenu = @($available | ForEach-Object { Get-SetupSolutionLabel -Solution $_ })

                $solIndex = Select-FromMenu -Title 'Select a solution to add' -Items $solMenu -PromptGuidanceLines @(
                    'Choose the next unmanaged solution to add to the list.'
                ) -PromptGuidanceDocRelativePath $HelpDocRelativePath -PromptGuidanceRef $HelpRef
                if ($null -ne $solIndex -and $solIndex -lt $available.Count) {
                    $selectedSolutions += $available[$solIndex]
                }
            }
            'Clear' {
                $selectedSolutions = @()
                Write-Host 'Solution list cleared.' -ForegroundColor Yellow
            }
            'Done' {
                return @($selectedSolutions)
            }
        }
    }
}

function Invoke-SetupSolutionActions {
    <#
    .SYNOPSIS
        Edits one selected solution's order and advanced settings.
    .DESCRIPTION
        Returns the ordered solution list after the user moves or removes the
        solution, and whether it was removed. The list is edited in place so the
        caller's ordering reflects moves. Advanced settings edit the supplied
        SolutionSettings map in place; callers persist the returned order and map.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Edits the actions available for one selected solution.')]
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][array]$Solutions,
        [Parameter(Mandatory)][int]$SolutionIndex,
        [Parameter()][System.Collections.IDictionary]$SolutionSettings,
        [Parameter()][string]$RepositoryRoot,
        [Parameter()][string]$HelpDocRelativePath = 'docs/config/alm-config.md',
        [Parameter()][string]$HelpRef
    )

    $index = $SolutionIndex
    $canEditAdvancedSettings = ($null -ne $SolutionSettings -and -not [string]::IsNullOrWhiteSpace($RepositoryRoot))
    while ($true) {
        $solutionLabel = Get-SetupSolutionLabel -Solution $Solutions[$index]
        $menuItems = @()
        if ($index -gt 0) {
            $menuItems += 'Move up'
        }
        if ($index -lt ($Solutions.Count - 1)) {
            $menuItems += 'Move down'
        }
        $menuItems += 'Remove solution'
        if ($canEditAdvancedSettings) {
            $menuItems += 'Advanced settings'
        }
        $menuItems += 'Done'

        $selection = Select-FromMenu `
            -Title "Manage solution '$solutionLabel'" `
            -Items $menuItems `
            -ActionItems @('Done') `
            -ActionSectionTitle '---' `
            -PromptGuidanceLines @(
                "Solution $($index + 1) of $($Solutions.Count) in dependency order."
                'Earlier solutions deploy first, so dependencies must appear before the solutions that use them.'
            ) `
            -PromptGuidanceDocRelativePath $HelpDocRelativePath `
            -PromptGuidanceRef $HelpRef

        if ($null -eq $selection) {
            return [pscustomobject]@{ Solutions = @($Solutions); Index = $index; Removed = $false }
        }

        switch ($menuItems[$selection]) {
            'Move up' {
                $previous = $Solutions[$index - 1]
                $Solutions[$index - 1] = $Solutions[$index]
                $Solutions[$index] = $previous
                $index--
            }
            'Move down' {
                $next = $Solutions[$index + 1]
                $Solutions[$index + 1] = $Solutions[$index]
                $Solutions[$index] = $next
                $index++
            }
            'Remove solution' {
                if (-not (Read-YesNo -Prompt "Remove solution '$solutionLabel'?" -DefaultNo)) {
                    continue
                }
                $remaining = @(
                    for ($solutionIndex = 0; $solutionIndex -lt $Solutions.Count; $solutionIndex++) {
                        if ($solutionIndex -ne $index) {
                            $Solutions[$solutionIndex]
                        }
                    }
                )
                return [pscustomobject]@{ Solutions = $remaining; Index = $index; Removed = $true }
            }
            'Advanced settings' {
                Invoke-SetupSolutionAdvancedSettings `
                    -Solution $Solutions[$index] `
                    -SolutionSettings $SolutionSettings `
                    -RepositoryRoot $RepositoryRoot `
                    -HelpDocRelativePath $HelpDocRelativePath `
                    -HelpRef $HelpRef
            }
            'Done' {
                return [pscustomobject]@{ Solutions = @($Solutions); Index = $index; Removed = $false }
            }
        }
    }
}

function Assert-SetupSolutionCodeApp {
    <#
    .SYNOPSIS
        Validates a repository-relative Code App project path.
    .DESCRIPTION
        Reuses the component-mapping containment rules and then requires the files
        that BUILD needs to install, build and package the app. Returns the normalized
        forward-slash relative path so callers can persist a stable value.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][string]$CodeAppPath,
        [Parameter(Mandatory)][string]$RepositoryRoot
    )

    $relativePath = Get-SetupComponentRelativePath -RepositoryRoot $RepositoryRoot -Path $CodeAppPath
    if ([string]::IsNullOrWhiteSpace($relativePath)) {
        throw 'A Code App path must point to its project folder, not the repository root.'
    }
    $fullPath = Join-Path $RepositoryRoot $relativePath
    if (-not (Test-Path -LiteralPath $fullPath -PathType Container)) {
        throw "Code App folder '$relativePath' does not exist in the repository."
    }
    foreach ($requiredFile in @('package.json', 'power.config.json')) {
        if (-not (Test-Path -LiteralPath (Join-Path $fullPath $requiredFile) -PathType Leaf)) {
            throw "Code App folder '$relativePath' must contain '$requiredFile'."
        }
    }
    if (-not (Test-Path -LiteralPath (Join-Path $fullPath 'package-lock.json') -PathType Leaf) -and
        -not (Test-Path -LiteralPath (Join-Path $fullPath 'npm-shrinkwrap.json') -PathType Leaf)) {
        throw "Code App folder '$relativePath' must contain package-lock.json or npm-shrinkwrap.json."
    }
    try {
        $null = Get-Content -LiteralPath (Join-Path $fullPath 'power.config.json') -Raw | ConvertFrom-Json
    }
    catch {
        throw "Code App folder '$relativePath' contains invalid power.config.json. $($_.Exception.Message)"
    }
    return $relativePath
}

function Assert-SetupSolutionCodeSite {
    <#
    .SYNOPSIS
        Validates a repository-relative Power Pages code site project path.
    .DESCRIPTION
        Mirrors Assert-SetupSolutionCodeApp: the folder must sit inside the repository and
        contain package.json, an npm lock file and a parseable powerpages.config.json,
        which BUILD and DEPLOY read for the build output folder and site name. Returns the
        normalized forward-slash relative path.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][string]$CodeSitePath,
        [Parameter(Mandatory)][string]$RepositoryRoot
    )

    $relativePath = Get-SetupComponentRelativePath -RepositoryRoot $RepositoryRoot -Path $CodeSitePath
    if ([string]::IsNullOrWhiteSpace($relativePath)) {
        throw 'A Code Site path must point to its project folder, not the repository root.'
    }
    $fullPath = Join-Path $RepositoryRoot $relativePath
    if (-not (Test-Path -LiteralPath $fullPath -PathType Container)) {
        throw "Code Site folder '$relativePath' does not exist in the repository."
    }
    foreach ($requiredFile in @('package.json', 'powerpages.config.json')) {
        if (-not (Test-Path -LiteralPath (Join-Path $fullPath $requiredFile) -PathType Leaf)) {
            throw "Code Site folder '$relativePath' must contain '$requiredFile'."
        }
    }
    if (-not (Test-Path -LiteralPath (Join-Path $fullPath 'package-lock.json') -PathType Leaf) -and
        -not (Test-Path -LiteralPath (Join-Path $fullPath 'npm-shrinkwrap.json') -PathType Leaf)) {
        throw "Code Site folder '$relativePath' must contain package-lock.json or npm-shrinkwrap.json."
    }
    try {
        $null = Get-Content -LiteralPath (Join-Path $fullPath 'powerpages.config.json') -Raw | ConvertFrom-Json
    }
    catch {
        throw "Code Site folder '$relativePath' contains invalid powerpages.config.json. $($_.Exception.Message)"
    }
    return $relativePath
}

function Invoke-SetupSolutionAdvancedSettings {
    <#
    .SYNOPSIS
        Edits the supported advanced alm-config.psd1 settings for one solution.
    .DESCRIPTION
        Edits the deployUnmanaged flag, service-account configuration key, Code App
        paths and publish method, Power Pages Code Site paths, and the per-solution
        solutionCheck.enabled override.
        Other mappings and checker settings are preserved. Code App and Code Site paths
        are validated against the repository before they are stored. Changes stay in the supplied
        settings map; publication writes them with the rest of setup.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Edits the advanced settings of one solution.')]
    [CmdletBinding()]
    [OutputType([void])]
    param(
        [Parameter(Mandatory)]$Solution,
        [Parameter(Mandatory)][System.Collections.IDictionary]$SolutionSettings,
        [Parameter(Mandatory)][string]$RepositoryRoot,
        [Parameter()][string]$HelpDocRelativePath = 'docs/config/alm-config.md',
        [Parameter()][string]$HelpRef
    )

    $solutionName = Get-SetupSolutionIdentity -Solution $Solution
    $solutionLabel = Get-SetupSolutionLabel -Solution $Solution
    $entry = $null
    $entryKey = $null
    foreach ($key in @($SolutionSettings.Keys)) {
        if ([string]$key -ieq $solutionName) {
            $entryKey = $key
            $entry = $SolutionSettings[$key]
            break
        }
    }
    if ($null -eq $entry) {
        $entryKey = $solutionName
        $entry = @{ name = $solutionName; deployUnmanaged = $false }
        $SolutionSettings[$entryKey] = $entry
    }
    if ($entry -isnot [System.Collections.IDictionary]) {
        throw "Solution settings for '$solutionName' must be an editable PowerShell data hashtable."
    }
    if (-not $entry.Contains('name') -or [string]::IsNullOrWhiteSpace([string]$entry['name'])) {
        $entry['name'] = $solutionName
    }

    while ($true) {
        $deployUnmanaged = [bool](Get-OptionalObjectPropertyValue -InputObject $entry -PropertyName 'deployUnmanaged')
        $serviceAccountKey = [string](Get-OptionalObjectPropertyValue -InputObject $entry -PropertyName 'serviceAccountUpnConfigKey')
        $codeApps = @(Get-OptionalObjectPropertyValue -InputObject $entry -PropertyName 'codeApps' |
                Where-Object { -not [string]::IsNullOrWhiteSpace([string]$_) })
        $codeSites = @(Get-OptionalObjectPropertyValue -InputObject $entry -PropertyName 'codeSites' |
                Where-Object { -not [string]::IsNullOrWhiteSpace([string]$_) })
        $publishMethod = [string](Get-OptionalObjectPropertyValue -InputObject $entry -PropertyName 'codeAppPublishMethod')
        if ([string]::IsNullOrWhiteSpace($publishMethod)) {
            $publishMethod = 'solution'
        }
        $checkValue = Get-OptionalObjectPropertyValue -InputObject $entry -PropertyName 'solutionCheck'

        $advancedSettingLabels = @(
            'Deploy unmanaged package'
            'Service account config key'
            'Code app paths'
            'Code app publish method'
            'Code site paths'
            'Solution check override'
        )
        $advancedSettingItems = @(Get-SetupSolutionAdvancedSettingsMenuItems -Entry $entry)
        $advancedMenuItems = @($advancedSettingItems) + @('Done')
        $advancedMenuRows = @(
            for ($rowIndex = 0; $rowIndex -lt $advancedSettingItems.Count; $rowIndex++) {
                [pscustomobject]@{
                    Cells = @(
                        $advancedSettingLabels[$rowIndex]
                        $advancedSettingItems[$rowIndex].Substring($advancedSettingLabels[$rowIndex].Length + 1).Trim()
                    )
                }
            }
        )
        $advancedMenuActions = @('Deploy', 'ServiceAccount', 'CodeApps', 'Publish', 'CodeSites', 'Check', 'Done')
        $selection = Select-FromMenu `
            -Title "Advanced settings for '$solutionLabel'" `
            -Items $advancedMenuItems `
            -MenuSections @(
                [pscustomobject]@{
                    Title = 'Solution settings'
                    StartIndex = 0
                    ItemCount = $advancedSettingItems.Count
                    IsAction = $false
                    Layout = 'Form'
                    Columns = @('Setting', 'Value')
                    Rows = $advancedMenuRows
                }
                [pscustomobject]@{ Title = 'More options'; StartIndex = $advancedSettingItems.Count; ItemCount = 1; IsAction = $true }
            ) `
            -PromptGuidanceLines @(
                'Each value is written to alm-config.psd1 when setup applies the repository change.'
                'Mappings and unrelated solution properties are preserved; maxParallel stays global.'
            ) `
            -PromptGuidanceDocRelativePath $HelpDocRelativePath `
            -PromptGuidanceRef $HelpRef

        if ($null -eq $selection) {
            return
        }
        $selectedAction = $advancedMenuActions[$selection]
        if ($selectedAction -eq 'Done') {
            return
        }

        switch ($selectedAction) {
            'Deploy' {
                $currentMode = if ($deployUnmanaged) { 'unmanaged' } else { 'managed' }
                $modeSelection = Select-FromMenu `
                    -Title "Deploy unmanaged package for '$solutionLabel' (current: $currentMode)" `
                    -Items @('Use the managed package (recommended)', 'Deploy the unmanaged package') `
                    -PromptGuidanceLines @(
                        'IMPORT always uses unmanaged packages; this choice controls managed-package deployments for this solution.'
                    ) `
                    -PromptGuidanceDocRelativePath $HelpDocRelativePath `
                    -PromptGuidanceRef $HelpRef
                if ($null -ne $modeSelection) {
                    $entry['deployUnmanaged'] = ($modeSelection -eq 1)
                }
            }
            'ServiceAccount' {
                $accountItems = @('Enter a configuration key')
                if (-not [string]::IsNullOrWhiteSpace($serviceAccountKey)) {
                    $accountItems += 'Use the default service account'
                }
                $accountMenuItems = @($accountItems + 'Done')
                $accountSelection = Select-FromMenu `
                    -Title "Service account config key for '$solutionLabel' (current: $(if ([string]::IsNullOrWhiteSpace($serviceAccountKey)) { 'default' } else { $serviceAccountKey }))" `
                    -Items $accountMenuItems `
                    -ActionItems @('Done') `
                    -ActionSectionTitle '---' `
                    -PromptGuidanceLines @(
                        'The key names an environment variable containing the service-account UPN used to own and activate this solution''s processes.'
                        'Leave the override unset to use the default service account.'
                    ) `
                    -PromptGuidanceDocRelativePath $HelpDocRelativePath `
                    -PromptGuidanceRef $HelpRef
                if ($null -ne $accountSelection -and $accountMenuItems[$accountSelection] -eq 'Use the default service account') {
                    $entry['serviceAccountUpnConfigKey'] = $null
                }
                elseif ($null -ne $accountSelection -and $accountMenuItems[$accountSelection] -eq 'Enter a configuration key') {
                    $accountKey = Read-TextWithDefault -Prompt "Service account config key for '$solutionLabel'" -DefaultValue $serviceAccountKey -AllowEmpty -PromptGuidanceLines @(
                        'Use an upper-case configuration key name, for example DataverseServiceAccountUpn.'
                    ) -PromptGuidanceDocRelativePath $HelpDocRelativePath -PromptGuidanceRef $HelpRef
                    if ([string]::IsNullOrWhiteSpace($accountKey)) {
                        $entry['serviceAccountUpnConfigKey'] = $null
                    }
                    else {
                        $entry['serviceAccountUpnConfigKey'] = $accountKey
                    }
                }
            }
            'CodeApps' {
                $currentPathsText = if ($codeApps.Count -eq 0) { 'none' } else { $codeApps -join ', ' }
                $pathItems = @("Add or edit code app paths: $currentPathsText")
                if ($codeApps.Count -gt 0) {
                    $pathItems += 'Remove all code app paths'
                }
                $pathMenuItems = @($pathItems + 'Done')
                $pathActions = @('Edit') + $(if ($codeApps.Count -gt 0) { @('Remove') } else { @() }) + @('Done')
                $pathSelection = Select-FromMenu `
                    -Title "Code app paths for '$solutionLabel'" `
                    -Items $pathMenuItems `
                    -ActionItems @('Done') `
                    -ActionSectionTitle '---' `
                    -PromptGuidanceLines @(
                        'Each project must contain package.json, a package lockfile, and power.config.json.'
                    ) `
                    -PromptGuidanceDocRelativePath $HelpDocRelativePath `
                    -PromptGuidanceRef $HelpRef
                if ($null -ne $pathSelection -and $pathActions[$pathSelection] -eq 'Remove') {
                    $entry['codeApps'] = @()
                }
                elseif ($null -ne $pathSelection -and $pathActions[$pathSelection] -eq 'Edit') {
                    $pathsText = Read-TextWithDefault -Prompt "Code app paths for '$solutionLabel' (comma separated)" -DefaultValue ($codeApps -join ', ') -AllowEmpty -PromptGuidanceLines @(
                        'Paths are relative to the repository root.'
                        'Use the previous menu action to remove all configured Code Apps.'
                    ) -PromptGuidanceDocRelativePath $HelpDocRelativePath -PromptGuidanceRef $HelpRef
                    $parsedPaths = @($pathsText -split ',' | ForEach-Object { $_.Trim() } | Where-Object { $_ })
                    try {
                        $validatedPaths = @(
                            foreach ($parsedPath in $parsedPaths) {
                                Assert-SetupSolutionCodeApp -CodeAppPath $parsedPath -RepositoryRoot $RepositoryRoot
                            }
                        )
                        if ($validatedPaths.Count -eq 0) {
                            $entry['codeApps'] = @()
                        }
                        else {
                            $entry['codeApps'] = @($validatedPaths | Select-Object -Unique)
                        }
                    }
                    catch {
                        Write-Host "$($_.Exception.Message) The Code App paths were not changed." -ForegroundColor Yellow
                    }
                }
            }
            'CodeSites' {
                $currentPathsText = if ($codeSites.Count -eq 0) { 'none' } else { $codeSites -join ', ' }
                $pathItems = @("Add or edit code site paths: $currentPathsText")
                if ($codeSites.Count -gt 0) {
                    $pathItems += 'Remove all code site paths'
                }
                $pathMenuItems = @($pathItems + 'Done')
                $pathActions = @('Edit') + $(if ($codeSites.Count -gt 0) { @('Remove') } else { @() }) + @('Done')
                $pathSelection = Select-FromMenu `
                    -Title "Code site paths for '$solutionLabel'" `
                    -Items $pathMenuItems `
                    -ActionItems @('Done') `
                    -ActionSectionTitle '---' `
                    -PromptGuidanceLines @(
                        'Each project must contain package.json, a package lockfile, and powerpages.config.json.'
                        'Setup does not create a deployment profile for code sites; the site resolves environment values at run time.'
                    ) `
                    -PromptGuidanceDocRelativePath $HelpDocRelativePath `
                    -PromptGuidanceRef $HelpRef
                if ($null -ne $pathSelection -and $pathActions[$pathSelection] -eq 'Remove') {
                    $entry['codeSites'] = @()
                }
                elseif ($null -ne $pathSelection -and $pathActions[$pathSelection] -eq 'Edit') {
                    $pathsText = Read-TextWithDefault -Prompt "Code site paths for '$solutionLabel' (comma separated)" -DefaultValue ($codeSites -join ', ') -AllowEmpty -PromptGuidanceLines @(
                        'Paths are relative to the repository root.'
                        'Use the previous menu action to remove all configured Code Sites.'
                    ) -PromptGuidanceDocRelativePath $HelpDocRelativePath -PromptGuidanceRef $HelpRef
                    $parsedPaths = @($pathsText -split ',' | ForEach-Object { $_.Trim() } | Where-Object { $_ })
                    try {
                        $validatedPaths = @(
                            foreach ($parsedPath in $parsedPaths) {
                                Assert-SetupSolutionCodeSite -CodeSitePath $parsedPath -RepositoryRoot $RepositoryRoot
                            }
                        )
                        if ($validatedPaths.Count -eq 0) {
                            $entry['codeSites'] = @()
                        }
                        else {
                            $entry['codeSites'] = @($validatedPaths | Select-Object -Unique)
                        }
                    }
                    catch {
                        Write-Host "$($_.Exception.Message) The Code Site paths were not changed." -ForegroundColor Yellow
                    }
                }
            }
            'Publish' {
                $methodSelection = Select-FromMenu `
                    -Title "Code app publish method for '$solutionLabel' (current: $publishMethod)" `
                    -Items @(
                        'Patch the solution package before import (recommended)'
                        'Use PAC code push after import'
                    ) `
                    -PromptGuidanceLines @(
                        'Solution packaging replaces the existing Code App component before import.'
                        'PAC push runs after import and requires a Power Platform API RBAC role.'
                    ) `
                    -PromptGuidanceDocRelativePath $HelpDocRelativePath `
                    -PromptGuidanceRef $HelpRef
                if ($null -ne $methodSelection) {
                    $entry['codeAppPublishMethod'] = @('solution', 'pac')[$methodSelection]
                }
            }
            'Check' {
                # The returned map holds explicit keys only, so an emptied map removes
                # the override and restores inheritance, while any retained key keeps
                # a partial override alongside the global settings.
                $updatedCheck = Invoke-SetupSolutionCheckerSettingsEditor `
                    -InitialSettings $checkValue `
                    -Scope Solution `
                    -HelpDocRelativePath $HelpDocRelativePath `
                    -HelpRef $HelpRef
                $entry['solutionCheck'] = if (@($updatedCheck.Keys).Count -eq 0) { $null } else { $updatedCheck }
            }
        }
    }
}

function Invoke-SetupSolutionSubItemAction {
    <#
    .SYNOPSIS
        Opens one selected solution's action menu from existing wizard state.
    .DESCRIPTION
        Reuses the solution records and edited configuration entries already held by
        the setup map so a solution subitem does not rediscover the DEV environment
        or ask for credentials again. Returns false when no completed selection is
        available, so the caller can fall back to normal discovery. The returned
        order and edits update SolutionData in place.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter()][AllowNull()][object]$SolutionData,
        [Parameter(Mandatory)][string]$SolutionName,
        [Parameter(Mandatory)][string]$RepositoryRoot,
        [Parameter()][string]$HelpDocRelativePath = 'docs/config/alm-config.md',
        [Parameter()][string]$HelpRef
    )

    if ($null -eq $SolutionData) {
        return $false
    }
    $solutionRecords = @((Get-OptionalObjectPropertyValue -InputObject $SolutionData -PropertyName 'SolutionRecords') | Where-Object { $null -ne $_ })
    $solutionEntries = @((Get-OptionalObjectPropertyValue -InputObject $SolutionData -PropertyName 'Solutions') | Where-Object { $null -ne $_ })
    if ($solutionRecords.Count -eq 0 -or $solutionEntries.Count -eq 0) {
        return $false
    }

    $solutionSettings = @{}
    foreach ($entry in $solutionEntries) {
        $entryName = Get-SetupSolutionIdentity -Solution $entry
        if (-not [string]::IsNullOrWhiteSpace($entryName) -and -not $solutionSettings.Contains($entryName)) {
            $solutionSettings[$entryName] = Copy-SetupDataValue -Value $entry
        }
    }

    $selectedSolutions = @(Select-OrderedSolution `
            -AvailableSolutions $solutionRecords `
            -InitiallySelectedSolutions $solutionRecords `
            -InitialSolutionName $SolutionName `
            -SolutionSettings $solutionSettings `
            -RepositoryRoot $RepositoryRoot `
            -HelpDocRelativePath $HelpDocRelativePath `
            -HelpRef $HelpRef)

    # Convert the returned order with the same helper the provider selection uses,
    # so removed solutions disappear and edited settings persist without writing.
    $updatedEntries = @(ConvertTo-SetupSolutionConfigEntry -SelectedSolutions $selectedSolutions -ExistingSolutions @($solutionSettings.Values))
    $SolutionData.Solutions = $updatedEntries
    $SolutionData.SolutionRecords = @($selectedSolutions)
    return $true
}

function Set-AlmConfigSolutionsInFile {
    <#
    .SYNOPSIS
        Replaces or inserts the solutions value in a PowerShell data file.
    .PARAMETER Solutions
        Objects or hashtables with name and optional truthy deployUnmanaged. The
        editable advanced fields (mappings, codeApps, codeSites, codeAppPublishMethod,
        serviceAccountUpnConfigKey and solutionCheck) are written when present; a
        present null removes a declaration that setup owns and an empty
        mappings/codeApps array drops it. Other incoming fields are ignored; names
        are single-quote escaped. For each name, the first case-insensitive existing
        match contributes its other properties, except legacy
        mappingFile/buildCommands, when its source hashtable is found.
    .DESCRIPTION
        ShouldProcess precedes reads and writes; rejection returns false. A missing
        file requires CreateIfMissing and uses an existing TemplatePath or a minimal
        root hashtable. Parses source and, when solutions already exists, imports
        restricted PowerShell data to match names to source entries. Replaces only
        the solutions value, preserving unrelated source. A selected list that already
        matches the committed data leaves the value text untouched. Parse/root/import
        errors throw. Returns whether the resulting text differs from the text read
        after creation, not whether a file was created. Writes are not transactional.
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory)][string]$ConfigPath,
        [Parameter(Mandatory)][array]$Solutions,
        [Parameter()][switch]$CreateIfMissing,
        [Parameter()][string]$TemplatePath
    )

    if (-not $PSCmdlet.ShouldProcess($ConfigPath, 'Update configured solutions')) { return $false }

    if (-not (Test-Path -LiteralPath $ConfigPath)) {
        if (-not $CreateIfMissing) {
            throw "alm-config.psd1 not found: $ConfigPath"
        }

        if (-not [string]::IsNullOrWhiteSpace($TemplatePath) -and (Test-Path -LiteralPath $TemplatePath)) {
            Copy-Item -LiteralPath $TemplatePath -Destination $ConfigPath -Force
        }
        else {
            $initialContent = "@{`n    solutions = @(`n    )`n}`n"
            Set-Content -LiteralPath $ConfigPath -Value $initialContent -NoNewline
        }
    }

    $configContent = Get-Content -LiteralPath $ConfigPath -Raw
    $tokens = $null
    $parseErrors = $null
    $ast = [System.Management.Automation.Language.Parser]::ParseInput($configContent, [ref]$tokens, [ref]$parseErrors)
    if ($parseErrors -and $parseErrors.Count -gt 0) {
        throw "Could not parse existing alm-config.psd1 '$ConfigPath': $($parseErrors[0].Message)"
    }

    # Extent offsets preserve unrelated source rather than reserializing the file.
    # The first non-nested hashtable is treated as the root configuration contract.
    $rootHashtable = $ast.Find({
        param($node)
        $node -is [System.Management.Automation.Language.HashtableAst]
    }, $false)

    if (-not $rootHashtable) {
        throw "Could not find the root hashtable in '$ConfigPath'."
    }

    $solutionsEntry = $rootHashtable.KeyValuePairs | Where-Object {
        $keyText = $_.Item1.Extent.Text.Trim()
        $keyText -in @('solutions', "'solutions'", '"solutions"')
    } | Select-Object -First 1

    $existingSolutions = @()
    $existingSolutionAsts = @()
    if ($solutionsEntry) {
        # Imported names identify selections; source extents preserve retained values
        # without reserializing nested mapping/buildCommand objects or custom settings.
        $existingConfig = Import-PowerShellDataFile -LiteralPath $ConfigPath
        $existingSolutions = @($existingConfig.solutions)
        $solutionArrayAst = $solutionsEntry.Item2.Find({
            param($node)
            $node -is [System.Management.Automation.Language.ArrayExpressionAst] -and
                $node.Parent -is [System.Management.Automation.Language.CommandExpressionAst] -and
                $node.Parent.Parent -eq $solutionsEntry.Item2
        }, $true)
        if ($solutionArrayAst) {
            # Only direct solution records belong in this positional lookup. Nested
            # hashtables/arrays are property data, not additional selected solutions.
            $existingSolutionAsts = @($solutionArrayAst.FindAll({
                param($node)
                $node -is [System.Management.Automation.Language.HashtableAst]
            }, $true) | Where-Object {
                $ancestor = $_.Parent
                while ($ancestor -and $ancestor -ne $solutionArrayAst -and
                    $ancestor -isnot [System.Management.Automation.Language.HashtableAst] -and
                    $ancestor -isnot [System.Management.Automation.Language.ArrayExpressionAst]) {
                    $ancestor = $ancestor.Parent
                }
                $ancestor -eq $solutionArrayAst
            })
        }
    }

    $solutionsArray = "@("
    if ($Solutions.Count -gt 0) {
        $solutionsArray += "`n"
        foreach ($solution in $Solutions) {
            $solutionName = [string]$solution.name
            $escapedSolutionName = $solutionName.Replace("'", "''")
            $solutionsArray += "        @{`n"
            $solutionsArray += "            name = '$escapedSolutionName'`n"
            if (Get-OptionalObjectPropertyValue -InputObject $solution -PropertyName 'deployUnmanaged') {
                $solutionsArray += "            deployUnmanaged = `$true`n"
            }

            $existingSolutionIndex = -1
            for ($index = 0; $index -lt $existingSolutions.Count; $index++) {
                if ([string]$existingSolutions[$index].name -ieq $solutionName) {
                    $existingSolutionIndex = $index
                    break
                }
            }
            $ownedPropertyNames = @('mappings', 'codeApps', 'codeSites', 'codeAppPublishMethod', 'serviceAccountUpnConfigKey', 'solutionCheck')
            $incomingOwnedProperties = @($ownedPropertyNames | Where-Object {
                    $solution -is [System.Collections.IDictionary] -and $solution.Contains($_)
                })
            $writtenOwnedProperties = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
            if ($existingSolutionIndex -ge 0 -and $existingSolutionIndex -lt $existingSolutionAsts.Count) {
                # Setup owns name/deployUnmanaged and the advanced solution properties.
                # Other inline/custom properties survive without reserialization. A null
                # incoming value removes a property that setup now owns instead of
                # retaining the previous declaration.
                foreach ($property in $existingSolutionAsts[$existingSolutionIndex].KeyValuePairs) {
                    $propertyName = [string]$property.Item1.SafeGetValue()
                    if ($propertyName -in @('name', 'deployUnmanaged', 'mappingFile', 'buildCommands')) { continue }
                    if ($incomingOwnedProperties -contains $propertyName) {
                        $ownedValue = Get-OptionalObjectPropertyValue -InputObject $solution -PropertyName $propertyName
                        [void]$writtenOwnedProperties.Add($propertyName)
                        if ($propertyName -eq 'codeAppPublishMethod' -and $null -ne $ownedValue -and [string]$ownedValue -notin @('solution', 'pac')) {
                            throw "Solution '$solutionName' codeAppPublishMethod '$ownedValue' is invalid. Use 'solution' or 'pac'."
                        }
                        if ($null -eq $ownedValue) { continue }
                        if ($propertyName -in @('mappings', 'codeApps', 'codeSites')) {
                            $ownedValue = @($ownedValue)
                            if ($ownedValue.Count -eq 0) { continue }
                        }
                        $serializedValue = ConvertTo-SetupPowerShellDataLiteral -Value $ownedValue -Indent 12
                        $solutionsArray += "            $($property.Item1.Extent.Text) = $serializedValue`n"
                        continue
                    }
                    $solutionsArray += "            $($property.Item1.Extent.Text) = $($property.Item2.Extent.Text)`n"
                }
            }
            foreach ($propertyName in $incomingOwnedProperties) {
                if ($writtenOwnedProperties.Contains($propertyName)) { continue }
                $ownedValue = Get-OptionalObjectPropertyValue -InputObject $solution -PropertyName $propertyName
                if ($propertyName -eq 'codeAppPublishMethod' -and $null -ne $ownedValue -and [string]$ownedValue -notin @('solution', 'pac')) {
                    throw "Solution '$solutionName' codeAppPublishMethod '$ownedValue' is invalid. Use 'solution' or 'pac'."
                }
                if ($null -eq $ownedValue) { continue }
                if ($propertyName -in @('mappings', 'codeApps', 'codeSites')) {
                    $ownedValue = @($ownedValue)
                    if ($ownedValue.Count -eq 0) { continue }
                }
                $serializedValue = ConvertTo-SetupPowerShellDataLiteral -Value $ownedValue -Indent 12
                $solutionsArray += "            $propertyName = $serializedValue`n"
            }
            $solutionsArray += "        }`n"
        }
        $solutionsArray += "    )"
    }
    else {
        $solutionsArray += "`n    )"
    }

    if ($solutionsEntry) {
        # A selected list that matches the committed data must not rewrite the value:
        # reserialization can reorder properties even though nothing changed.
        try {
            $generatedSolutions = ConvertFrom-AlmSetupPowerShellDataValue -Text $solutionsArray
            if (Test-SetupConfigurationDataEqual -Left @($existingSolutions) -Right @($generatedSolutions)) {
                return $false
            }
        }
        catch {
            Write-Verbose "Comparing generated solutions as text because they could not be imported: $($_.Exception.Message)"
        }

        $valueExtent = $solutionsEntry.Item2.Extent
        $updatedContent = $configContent.Substring(0, $valueExtent.StartOffset) + $solutionsArray + $configContent.Substring($valueExtent.EndOffset)
    }
    else {
        $insertOffset = $rootHashtable.Extent.EndOffset - 1
        $lineEnding = if ($configContent -match "`r`n") { "`r`n" } else { "`n" }
        $insertText = "$lineEnding    solutions = $solutionsArray$lineEnding"
        $updatedContent = $configContent.Substring(0, $insertOffset) + $insertText + $configContent.Substring($insertOffset)
    }

    $hasChanges = ($updatedContent -ne $configContent)
    if ($hasChanges) {
        Set-Content -LiteralPath $ConfigPath -Value $updatedContent -NoNewline
    }

    return $hasChanges
}

function Get-SolutionCheckEnabledFromConfigContent {
    # Inspect the syntax tree without executing repository data; commented examples are excluded.
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter()][AllowEmptyString()][string]$ConfigContent
    )

    if ([string]::IsNullOrWhiteSpace($ConfigContent)) {
        return $false
    }

    $tokens = $null
    $parseErrors = $null
    $configAst = [System.Management.Automation.Language.Parser]::ParseInput($ConfigContent, [ref]$tokens, [ref]$parseErrors)
    if ($parseErrors.Count -gt 0) {
        throw "Unable to inspect alm-config.psd1 for BUILD solution-check settings: $($parseErrors[0].Message)"
    }

    foreach ($configurationHashtable in $configAst.FindAll({
        param($node)
        $node -is [System.Management.Automation.Language.HashtableAst]
    }, $true)) {
        foreach ($configurationEntry in $configurationHashtable.KeyValuePairs) {
            if (
                $configurationEntry.Item1 -isnot [System.Management.Automation.Language.StringConstantExpressionAst] -or
                $configurationEntry.Item1.Value -ine 'solutionCheck'
            ) {
                continue
            }

            $solutionCheckHashtable = $configurationEntry.Item2.Find({
                param($node)
                $node -is [System.Management.Automation.Language.HashtableAst]
            }, $true)
            if ($null -eq $solutionCheckHashtable) {
                continue
            }

            foreach ($setting in $solutionCheckHashtable.KeyValuePairs) {
                if (
                    $setting.Item1 -is [System.Management.Automation.Language.StringConstantExpressionAst] -and
                    $setting.Item1.Value -ieq 'enabled' -and
                    $setting.Item2.Extent.Text.Trim() -ieq '$true'
                ) {
                    return $true
                }
            }
        }
    }

    return $false
}

function Set-AlmConfigSolutionCheckEnabledInFile {
    <#
    .SYNOPSIS
        Sets solutionCheck.enabled to the requested flag.
    .DESCRIPTION
        Updates only the enabled key of an existing solutionCheck hashtable, so checker
        subsettings such as geo, failThreshold and ruleSet are retained. The enabled key
        is inserted when absent. solutionCheck is written as a whole block only when it
        is missing or not a hashtable. Other root settings are preserved by AST offsets.
        ShouldProcess rejection returns false before I/O. Missing files require
        CreateIfMissing and use an existing template or minimal hashtable.
        Parse/root errors throw. Returns text-change status after any initial
        creation; file writes are not transactional.
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory)][string]$ConfigPath,
        [Parameter(Mandatory)][bool]$Enabled,
        [Parameter()][switch]$CreateIfMissing,
        [Parameter()][string]$TemplatePath
    )

    if (-not $PSCmdlet.ShouldProcess($ConfigPath, 'Update solution checker configuration')) { return $false }

    if (-not (Test-Path -LiteralPath $ConfigPath)) {
        if (-not $CreateIfMissing) {
            throw "alm-config.psd1 not found: $ConfigPath"
        }

        if (-not [string]::IsNullOrWhiteSpace($TemplatePath) -and (Test-Path -LiteralPath $TemplatePath)) {
            Copy-Item -LiteralPath $TemplatePath -Destination $ConfigPath -Force
        }
        else {
            Set-Content -LiteralPath $ConfigPath -Value "@{`n}`n" -NoNewline
        }
    }

    $configContent = Get-Content -LiteralPath $ConfigPath -Raw
    $enabledLiteral = if ($Enabled) { '$true' } else { '$false' }
    $solutionCheckBlock = "@{`n        enabled = $enabledLiteral`n    }"

    $tokens = $null
    $parseErrors = $null
    $ast = [System.Management.Automation.Language.Parser]::ParseInput($configContent, [ref]$tokens, [ref]$parseErrors)
    if ($parseErrors -and $parseErrors.Count -gt 0) {
        throw "Could not parse existing alm-config.psd1 '$ConfigPath': $($parseErrors[0].Message)"
    }

    $rootHashtable = $ast.Find({
        param($node)
        $node -is [System.Management.Automation.Language.HashtableAst]
    }, $false)

    if (-not $rootHashtable) {
        throw "Could not find the root hashtable in '$ConfigPath'."
    }

    $solutionCheckEntry = $rootHashtable.KeyValuePairs | Where-Object {
        $keyText = $_.Item1.Extent.Text.Trim()
        $keyText -in @('solutionCheck', "'solutionCheck'", '"solutionCheck"')
    } | Select-Object -First 1

    $lineEnding = if ($configContent -match "`r`n") { "`r`n" } else { "`n" }

    $solutionCheckHashtable = $null
    if ($solutionCheckEntry) {
        $solutionCheckHashtable = $solutionCheckEntry.Item2.Find({
            param($node)
            $node -is [System.Management.Automation.Language.HashtableAst]
        }, $false)
    }

    if ($solutionCheckEntry -and -not $solutionCheckHashtable) {
        $valueExtent = $solutionCheckEntry.Item2.Extent
        $updatedContent = $configContent.Substring(0, $valueExtent.StartOffset) + $solutionCheckBlock + $configContent.Substring($valueExtent.EndOffset)
    }
    elseif ($solutionCheckHashtable) {
        $enabledEntry = $solutionCheckHashtable.KeyValuePairs | Where-Object {
            $keyText = $_.Item1.Extent.Text.Trim()
            $keyText -in @('enabled', "'enabled'", '"enabled"')
        } | Select-Object -First 1

        if ($enabledEntry) {
            $valueExtent = $enabledEntry.Item2.Extent
            $updatedContent = $configContent.Substring(0, $valueExtent.StartOffset) + $enabledLiteral + $configContent.Substring($valueExtent.EndOffset)
        }
        else {
            $insertOffset = $solutionCheckHashtable.Extent.EndOffset - 1
            $insertText = "$lineEnding        enabled = $enabledLiteral$lineEnding    "
            $updatedContent = $configContent.Substring(0, $insertOffset) + $insertText + $configContent.Substring($insertOffset)
        }
    }
    else {
        $insertOffset = $rootHashtable.Extent.EndOffset - 1
        $insertText = "$lineEnding    solutionCheck = $solutionCheckBlock$lineEnding"
        $updatedContent = $configContent.Substring(0, $insertOffset) + $insertText + $configContent.Substring($insertOffset)
    }

    $hasChanges = ($updatedContent -ne $configContent)
    if ($hasChanges) {
        Set-Content -LiteralPath $ConfigPath -Value $updatedContent -NoNewline
    }

    return $hasChanges
}

function Get-SolutionCheckerDefaultSettings {
    <#
    .SYNOPSIS
        Returns the shipped global Solution Checker settings.
    .DESCRIPTION
        Values mirror alm-config-defaults.psd1. Each call returns fresh arrays so an
        editor, a summary or the file writer cannot mutate another caller's value.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Returns the complete default settings set as one value.')]
    [CmdletBinding()]
    [OutputType([System.Collections.Specialized.OrderedDictionary])]
    param()

    return [ordered]@{
        enabled           = $false
        geo               = 'Europe'
        failThreshold     = 'Critical'
        ruleSet           = 'Solution Checker'
        excludedFiles     = @()
        ruleLevelOverride = @()
        maxParallel       = 4
    }
}

function Get-SolutionCheckerExplicitSettings {
    <#
    .SYNOPSIS
        Reads the checker settings that a solutionCheck value declares explicitly.
    .DESCRIPTION
        Returns only supported keys, in shipped-default order, so callers can show and
        persist overrides without materializing defaults. A missing key means inherit,
        which is how per-solution overrides and the guided editors represent defaults.
        Unknown keys are ignored here and remain untouched in alm-config.psd1.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Returns the explicitly configured settings set as one value.')]
    [CmdletBinding()]
    [OutputType([System.Collections.Specialized.OrderedDictionary])]
    param([Parameter()][AllowNull()]$SolutionCheck)

    $settings = [ordered]@{}
    if ($SolutionCheck -isnot [System.Collections.IDictionary]) {
        return $settings
    }
    foreach ($key in (Get-SolutionCheckerDefaultSettings).Keys) {
        if ($SolutionCheck.Contains($key)) {
            $settings[$key] = Copy-SetupDataValue -Value $SolutionCheck[$key]
        }
    }
    return $settings
}

function Format-SolutionCheckerSettingValue {
    <#
    .SYNOPSIS
        Formats one checker setting for a menu label or summary.
    .DESCRIPTION
        Boolean and scalar values render as their PowerShell text. Exclusion patterns
        and rule overrides show a short count so a long configuration cannot break the
        menu layout; an empty array renders as none.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][string]$Name,
        [Parameter()][AllowNull()]$Value
    )

    switch ($Name) {
        'enabled' { return $(if ([bool]$Value) { 'true' } else { 'false' }) }
        'excludedFiles' {
            $items = @($Value | Where-Object { -not [string]::IsNullOrWhiteSpace([string]$_) })
            if ($items.Count -eq 0) { return 'none' }
            if ($items.Count -eq 1) { return [string]$items[0] }
            return "$($items.Count) patterns"
        }
        'ruleLevelOverride' {
            if ($Value -is [string]) {
                if ([string]::IsNullOrWhiteSpace($Value)) { return 'none' }
                return "JSON file: $Value"
            }
            $items = @($Value)
            if ($items.Count -eq 0) { return 'none' }
            if ($items.Count -eq 1) { return '1 override' }
            return "$($items.Count) overrides"
        }
        default { return [string]$Value }
    }
}

function Test-SolutionCheckerSettings {
    <#
    .SYNOPSIS
        Validates supported Solution Checker settings.
    .DESCRIPTION
        Accepts a partial global or per-solution override; only present keys are
        validated. Rejects values that BUILD cannot consume: a non-Boolean enabled,
        blank geography or rule set, an unknown severity, non-string exclusions, rule
        overrides without an Id and supported OverrideLevel, or maxParallel outside
        1 through 8. Throws on the first problem and returns true when valid.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Validates the settings collection as one value.')]
    [CmdletBinding()]
    [OutputType([bool])]
    param([Parameter(Mandatory)][System.Collections.IDictionary]$Settings)

    $severities = @('Critical', 'High', 'Medium', 'Low', 'Informational')
    if ($Settings.Contains('enabled') -and $Settings.enabled -isnot [bool]) {
        throw "Solution Checker setting 'enabled' must be a Boolean."
    }
    if ($Settings.Contains('geo') -and ($Settings.geo -isnot [string] -or [string]::IsNullOrWhiteSpace($Settings.geo))) {
        throw "Solution Checker setting 'geo' must be non-empty text."
    }
    if ($Settings.Contains('failThreshold') -and [string]$Settings.failThreshold -notin $severities) {
        throw "Solution Checker setting 'failThreshold' must be $($severities -join ', ')."
    }
    if ($Settings.Contains('ruleSet') -and ($Settings.ruleSet -isnot [string] -or [string]::IsNullOrWhiteSpace($Settings.ruleSet))) {
        throw "Solution Checker setting 'ruleSet' must be non-empty text or 'none'."
    }
    if ($Settings.Contains('excludedFiles')) {
        $excludedFiles = $Settings.excludedFiles
        if ($excludedFiles -is [string]) {
            if ([string]::IsNullOrWhiteSpace($excludedFiles)) {
                throw "Solution Checker setting 'excludedFiles' cannot contain a blank pattern."
            }
        }
        elseif ($excludedFiles -isnot [System.Collections.IList]) {
            throw "Solution Checker setting 'excludedFiles' must be a string or an array of strings."
        }
        elseif (@($excludedFiles | Where-Object { $_ -isnot [string] -or [string]::IsNullOrWhiteSpace($_) }).Count -gt 0) {
            throw "Solution Checker setting 'excludedFiles' must contain only non-empty strings."
        }
    }
    if ($Settings.Contains('ruleLevelOverride')) {
        $overrides = @($Settings.ruleLevelOverride)
        if ($Settings.ruleLevelOverride -is [string]) {
            if ([string]::IsNullOrWhiteSpace($Settings.ruleLevelOverride)) {
                throw "Solution Checker setting 'ruleLevelOverride' cannot be a blank path."
            }
            $overrides = @()
        }
        foreach ($override in $overrides) {
            if ($override -isnot [System.Collections.IDictionary]) {
                throw "Solution Checker setting 'ruleLevelOverride' must be a JSON file path, a hashtable, or an array of override hashtables."
            }
            $id = Get-OptionalObjectPropertyValue -InputObject $override -PropertyName 'Id'
            if ([string]::IsNullOrWhiteSpace([string]$id)) {
                throw "Each Solution Checker rule level override must have a non-empty Id."
            }
            $level = Get-OptionalObjectPropertyValue -InputObject $override -PropertyName 'OverrideLevel'
            if ([string]::IsNullOrWhiteSpace([string]$level) -or [string]$level -notin $severities) {
                throw "Each Solution Checker rule level override needs an OverrideLevel of $($severities -join ', ')."
            }
        }
    }
    if ($Settings.Contains('maxParallel')) {
        if ($Settings.maxParallel -isnot [int] -or [int]$Settings.maxParallel -lt 1 -or [int]$Settings.maxParallel -gt 8) {
            throw "Solution Checker setting 'maxParallel' must be an integer from 1 through 8."
        }
    }
    return $true
}

function Get-SolutionCheckerEffectiveSettings {
    <#
    .SYNOPSIS
        Merges shipped defaults, global settings and an optional solution override.
    .DESCRIPTION
        Later sources win per key, and arrays replace rather than concatenate here
        because this view is only for display and validation. BUILD performs the real
        inheritance and concatenates arrays. The merged result is validated before it
        is returned, so a caller cannot render or persist an invalid combination.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Returns the effective settings set as one value.')]
    [CmdletBinding()]
    [OutputType([System.Collections.Specialized.OrderedDictionary])]
    param(
        [Parameter()][AllowNull()][System.Collections.IDictionary]$Global,
        [Parameter()][AllowNull()][System.Collections.IDictionary]$Override
    )

    $effective = Get-SolutionCheckerDefaultSettings
    foreach ($source in @($Global, $Override)) {
        if ($null -eq $source) { continue }
        foreach ($key in @($effective.Keys)) {
            if ($source.Contains($key)) {
                $effective[$key] = Copy-SetupDataValue -Value $source[$key]
            }
        }
    }
    [void](Test-SolutionCheckerSettings -Settings $effective)
    return $effective
}

function Get-SolutionCheckerSettingsSummary {
    <#
    .SYNOPSIS
        Summarizes existing checker settings for setup menus.
    .DESCRIPTION
        Reports the enabled state and only values that differ from the shipped
        defaults, so the setup map shows why checking runs without listing every
        inherited default. Accepts a partial set and treats missing keys as defaults.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter()][AllowNull()][System.Collections.IDictionary]$Settings)

    try {
        $effective = Get-SolutionCheckerEffectiveSettings -Global $Settings
    }
    catch {
        # A hand-edited invalid value must not stop the setup map from rendering;
        # the editor and apply still reject it with the detailed message.
        return "Invalid Solution Checker configuration: $($_.Exception.Message)"
    }
    $defaults = Get-SolutionCheckerDefaultSettings
    $parts = @("Solution checking $(if ($effective.enabled) { 'enabled' } else { 'disabled' })")
    foreach ($key in @('geo', 'failThreshold', 'ruleSet', 'excludedFiles', 'ruleLevelOverride', 'maxParallel')) {
        $valueText = ConvertTo-SetupPowerShellDataLiteral -Value $effective[$key]
        $defaultText = ConvertTo-SetupPowerShellDataLiteral -Value $defaults[$key]
        if ($valueText -ne $defaultText) {
            $label = switch ($key) {
                'geo' { 'geo' }
                'failThreshold' { 'threshold' }
                'ruleSet' { 'rule set' }
                'excludedFiles' { 'excluded files' }
                'ruleLevelOverride' { 'rule overrides' }
                'maxParallel' { 'max parallel' }
            }
            $parts += ('{0}: {1}' -f $label, (Format-SolutionCheckerSettingValue -Name $key -Value $effective[$key]))
        }
    }
    return $parts -join '; '
}

function Set-SetupSolutionCheckerSetting {
    <#
    .SYNOPSIS
        Validates and stores one explicit checker setting.
    .DESCRIPTION
        Tests the modified map before mutating the caller's dictionary, so an invalid
        typed value leaves the previous setting intact. The dictionary identity is
        preserved because callers hold it in wizard state.
    .OUTPUTS
        System.Boolean
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Mutates only the in-memory editor map that the caller owns.')]
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory)][System.Collections.IDictionary]$Settings,
        [Parameter(Mandatory)][string]$Key,
        [Parameter()][AllowNull()]$Value
    )

    $candidate = [ordered]@{}
    foreach ($existingKey in $Settings.Keys) {
        $candidate[$existingKey] = Copy-SetupDataValue -Value $Settings[$existingKey]
    }
    $candidate[$Key] = Copy-SetupDataValue -Value $Value
    try {
        [void](Test-SolutionCheckerSettings -Settings $candidate)
    }
    catch {
        Write-Host "$($_.Exception.Message) The setting was not changed." -ForegroundColor Yellow
        return $false
    }
    $Settings[$Key] = Copy-SetupDataValue -Value $Value
    return $true
}

function Invoke-SetupSolutionCheckerSettingsEditor {
    <#
    .SYNOPSIS
        Edits global or per-solution Solution Checker settings.
    .DESCRIPTION
        Every form field shows the effective value and marks inherited keys. Global
        scope includes maxParallel;
        solution scope omits it because BUILD reads it only from the global block.
        Selecting a setting writes it to the returned map, and the reset action clears
        the map so shipped defaults or global inheritance apply again. The input map
        and returned map contain explicit keys only; defaults are never stored unless
        the user selects them. Typed values are validated before they replace a value,
        so an invalid entry leaves the previous setting intact. The caller decides
        whether and how to persist the returned map.
    .PARAMETER Scope
        Global edits top-level solutionCheck. Solution edits one solutions[].solutionCheck
        override and offers inheritance instead of shipped defaults.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Edits the settings collection as one value.')]
    [CmdletBinding()]
    [OutputType([System.Collections.Specialized.OrderedDictionary])]
    param(
        [Parameter()][AllowNull()][System.Collections.IDictionary]$InitialSettings,
        [Parameter()][ValidateSet('Global', 'Solution')][string]$Scope = 'Global',
        [Parameter()][string]$HelpDocRelativePath = 'docs/config/alm-config.md',
        [Parameter()][string]$HelpRef
    )

    $settings = Get-SolutionCheckerExplicitSettings -SolutionCheck $InitialSettings
    $solutionScope = $Scope -eq 'Solution'
    $resetLabel = if ($solutionScope) { 'Clear the per-solution override' } else { 'Reset to shipped defaults' }
    $clearLabel = if ($solutionScope) { 'Use the global value' } else { 'Use the shipped default' }
    $guidanceLines = if ($solutionScope) {
        @(
            'Unset values inherit the global Solution Checker settings.'
            'Arrays such as excludedFiles are merged with the global arrays by BUILD.'
            'maxParallel is configured globally because it applies to the whole BUILD run.'
        )
    }
    else {
        @(
            'Solution Checker runs during BUILD for solutions whose merged enabled value is true.'
            'These global values are inherited by every per-solution override.'
            'maxParallel limits how many solution checks run concurrently.'
        )
    }
    $severities = @('Critical', 'High', 'Medium', 'Low', 'Informational')

    while ($true) {
        $effective = Get-SolutionCheckerEffectiveSettings -Global $(if ($solutionScope) { $null } else { $settings }) -Override $(if ($solutionScope) { $settings } else { $null })
        $inheritedSuffix = if ($solutionScope) { ' (inherited)' } else { ' (default)' }
        $menuItems = @(
            "Enabled: $(Format-SolutionCheckerSettingValue -Name enabled -Value $effective.enabled)$(if (-not $settings.Contains('enabled')) { $inheritedSuffix })"
            "Geography: $(Format-SolutionCheckerSettingValue -Name geo -Value $effective.geo)$(if (-not $settings.Contains('geo')) { $inheritedSuffix })"
            "Fail threshold: $(Format-SolutionCheckerSettingValue -Name failThreshold -Value $effective.failThreshold)$(if (-not $settings.Contains('failThreshold')) { $inheritedSuffix })"
            "Rule set: $(Format-SolutionCheckerSettingValue -Name ruleSet -Value $effective.ruleSet)$(if (-not $settings.Contains('ruleSet')) { $inheritedSuffix })"
            "Excluded files: $(Format-SolutionCheckerSettingValue -Name excludedFiles -Value $effective.excludedFiles)$(if (-not $settings.Contains('excludedFiles')) { $inheritedSuffix })"
            "Rule level overrides: $(Format-SolutionCheckerSettingValue -Name ruleLevelOverride -Value $effective.ruleLevelOverride)$(if (-not $settings.Contains('ruleLevelOverride')) { $inheritedSuffix })"
        )
        $menuActions = @('Enabled', 'Geography', 'Threshold', 'RuleSet', 'ExcludedFiles', 'RuleOverrides')
        if (-not $solutionScope) {
            $menuItems += "Max parallel: $(Format-SolutionCheckerSettingValue -Name maxParallel -Value $effective.maxParallel)$(if (-not $settings.Contains('maxParallel')) { $inheritedSuffix })"
            $menuActions += 'MaxParallel'
        }
        $fieldCount = $menuItems.Count
        $formRows = @(
            for ($rowIndex = 0; $rowIndex -lt $fieldCount; $rowIndex++) {
                $separator = $menuItems[$rowIndex].IndexOf(':')
                [pscustomobject]@{
                    Cells = @(
                        $menuItems[$rowIndex].Substring(0, $separator)
                        $menuItems[$rowIndex].Substring($separator + 1).Trim()
                    )
                }
            }
        )
        $menuItems += $resetLabel
        $menuItems += 'Done'
        $menuActions += @('Reset', 'Done')

        $title = if ($solutionScope) {
            "Solution check override (current: $(Get-SetupSolutionCheckOverrideText -SolutionCheck $settings))"
        }
        else {
            'Configure Solution Checker'
        }
        $selection = Select-FromMenu `
            -Title $title `
            -Items $menuItems `
            -MenuSections @(
                [pscustomobject]@{
                    Title = 'Solution Checker settings'
                    StartIndex = 0
                    ItemCount = $fieldCount
                    IsAction = $false
                    Layout = 'Form'
                    Columns = @('Setting', 'Value')
                    Rows = $formRows
                }
                [pscustomobject]@{ Title = 'More options'; StartIndex = $fieldCount; ItemCount = 2; IsAction = $true }
            ) `
            -PromptGuidanceLines $guidanceLines `
            -PromptGuidanceDocRelativePath $HelpDocRelativePath `
            -PromptGuidanceRef $HelpRef
        if ($null -eq $selection) {
            return $settings
        }

        switch ($menuActions[$selection]) {
            'Enabled' {
                $enabledItems = if ($solutionScope) { @($clearLabel, 'Enabled', 'Disabled') } else { @('Enabled', 'Disabled') }
                $enabledSelection = Select-FromMenu `
                    -Title "Solution checking enabled (current: $(Format-SolutionCheckerSettingValue -Name enabled -Value $effective.enabled))" `
                    -Items $enabledItems `
                    -PromptGuidanceLines @('BUILD checks only solutions whose merged enabled value is true.') `
                    -PromptGuidanceDocRelativePath $HelpDocRelativePath `
                    -PromptGuidanceRef $HelpRef
                if ($null -ne $enabledSelection) {
                    if ($solutionScope -and $enabledSelection -eq 0) {
                        $settings.Remove('enabled')
                    }
                    else {
                        [void](Set-SetupSolutionCheckerSetting -Settings $settings -Key 'enabled' -Value ($enabledItems[$enabledSelection] -eq 'Enabled'))
                    }
                }
            }
            'Geography' {
                $value = Read-TextWithDefault `
                    -Prompt "Solution Checker geography$(if ($solutionScope) { ' (leave empty to inherit)' } else { '' })" `
                    -DefaultValue ([string]$effective.geo) `
                    -AllowEmpty `
                    -PromptGuidanceLines @(
                        'Use a checker geography such as Europe, UnitedStates or Japan.'
                        $(if ($solutionScope) { 'Leave empty to inherit the global value.' } else { 'Leave empty to use the shipped default.' })
                    ) `
                    -PromptGuidanceDocRelativePath $HelpDocRelativePath `
                    -PromptGuidanceRef $HelpRef
                if ($null -ne $value) {
                    if ([string]::IsNullOrWhiteSpace($value)) {
                        $settings.Remove('geo')
                    }
                    else {
                        [void](Set-SetupSolutionCheckerSetting -Settings $settings -Key 'geo' -Value ([string]$value).Trim())
                    }
                }
            }
            'Threshold' {
                $thresholdItems = @($severities)
                if ($solutionScope) {
                    $thresholdItems = @($clearLabel) + $thresholdItems
                }
                $thresholdSelection = Select-FromMenu `
                    -Title "Fail when findings reach this severity (current: $($effective.failThreshold))" `
                    -Items $thresholdItems `
                    -PromptGuidanceLines @('BUILD fails when the highest finding has this severity or higher.') `
                    -PromptGuidanceDocRelativePath $HelpDocRelativePath `
                    -PromptGuidanceRef $HelpRef
                if ($null -ne $thresholdSelection) {
                    if ($solutionScope -and $thresholdSelection -eq 0) {
                        $settings.Remove('failThreshold')
                    }
                    else {
                        [void](Set-SetupSolutionCheckerSetting -Settings $settings -Key 'failThreshold' -Value $thresholdItems[$thresholdSelection])
                    }
                }
            }
            'RuleSet' {
                $value = Read-TextWithDefault `
                    -Prompt "Solution Checker rule set$(if ($solutionScope) { ' (leave empty to inherit)' } else { '' })" `
                    -DefaultValue ([string]$effective.ruleSet) `
                    -AllowEmpty `
                    -PromptGuidanceLines @(
                        'Use Solution Checker, AppSource Certification, a rule-set GUID, or none to omit --ruleSet.'
                        $(if ($solutionScope) { 'Leave empty to inherit the global value.' } else { 'Leave empty to use the shipped default.' })
                    ) `
                    -PromptGuidanceDocRelativePath $HelpDocRelativePath `
                    -PromptGuidanceRef $HelpRef
                if ($null -ne $value) {
                    if ([string]::IsNullOrWhiteSpace($value)) {
                        $settings.Remove('ruleSet')
                    }
                    else {
                        [void](Set-SetupSolutionCheckerSetting -Settings $settings -Key 'ruleSet' -Value ([string]$value).Trim())
                    }
                }
            }
            'ExcludedFiles' {
                $excludedItems = @('Edit excluded file patterns')
                if ($settings.Contains('excludedFiles')) {
                    $excludedItems += $clearLabel
                }
                $excludedSelection = Select-FromMenu `
                    -Title "Excluded files (current: $(Format-SolutionCheckerSettingValue -Name excludedFiles -Value $effective.excludedFiles))" `
                    -Items $excludedItems `
                    -PromptGuidanceLines @('Patterns are resolved from solutions/<name>; global and solution patterns are combined.') `
                    -PromptGuidanceDocRelativePath $HelpDocRelativePath `
                    -PromptGuidanceRef $HelpRef
                if ($null -eq $excludedSelection) { continue }
                if ($excludedSelection -eq 0) {
                    $current = if ($settings.Contains('excludedFiles')) { $settings['excludedFiles'] } else { @() }
                    $currentText = if ($current -is [string]) { $current } else { @($current) -join ', ' }
                    $value = Read-TextWithDefault `
                        -Prompt 'Excluded file patterns (comma separated)' `
                        -DefaultValue $currentText `
                        -AllowEmpty `
                        -PromptGuidanceLines @(
                            'Enter one or more file or folder glob patterns separated by commas.'
                            $(if ($solutionScope) { 'Leave empty to inherit the global patterns.' } else { 'Leave empty to use the shipped default of no patterns.' })
                        ) `
                        -PromptGuidanceDocRelativePath $HelpDocRelativePath `
                        -PromptGuidanceRef $HelpRef
                    if ($null -ne $value) {
                        if ([string]::IsNullOrWhiteSpace($value)) {
                            $settings.Remove('excludedFiles')
                        }
                        else {
                            $items = @($value -split ',' | ForEach-Object { $_.Trim() } | Where-Object { $_ })
                            [void](Set-SetupSolutionCheckerSetting -Settings $settings -Key 'excludedFiles' -Value @($items))
                        }
                    }
                }
                else {
                    $settings.Remove('excludedFiles')
                }
            }
            'RuleOverrides' {
                $overrideItems = @('Edit rule level overrides')
                if ($settings.Contains('ruleLevelOverride')) {
                    $overrideItems += $clearLabel
                }
                $overrideSelection = Select-FromMenu `
                    -Title "Rule level overrides (current: $(Format-SolutionCheckerSettingValue -Name ruleLevelOverride -Value $effective.ruleLevelOverride))" `
                    -Items $overrideItems `
                    -PromptGuidanceLines @('Overrides set the reported severity of individual checker rules.') `
                    -PromptGuidanceDocRelativePath $HelpDocRelativePath `
                    -PromptGuidanceRef $HelpRef
                if ($null -eq $overrideSelection) { continue }
                if ($overrideSelection -eq 0) {
                    $current = if ($settings.Contains('ruleLevelOverride')) { $settings['ruleLevelOverride'] } else { @() }
                    $currentText = if ($current -is [string]) { $current } else { ConvertTo-SetupPowerShellDataLiteral -Value @($current) }
                    $value = Read-TextWithDefault `
                        -Prompt 'Rule level overrides (PowerShell array, hashtable, or JSON file path)' `
                        -DefaultValue $currentText `
                        -AllowEmpty `
                        -PromptGuidanceLines @(
                            'Enter a PowerShell data value such as @(@{ Id = ''meta-remove-dup-reg''; OverrideLevel = ''Medium'' }).'
                            'A JSON file path is passed to PAC unchanged.'
                            $(if ($solutionScope) { 'Leave empty to inherit the global overrides.' } else { 'Leave empty to use the shipped default of no overrides.' })
                        ) `
                        -PromptGuidanceDocRelativePath $HelpDocRelativePath `
                        -PromptGuidanceRef $HelpRef
                    if ($null -ne $value) {
                        if ([string]::IsNullOrWhiteSpace($value)) {
                            $settings.Remove('ruleLevelOverride')
                        }
                        else {
                            try {
                                $parsed = ConvertFrom-AlmConfigContentForSetup -ConfigContent "@{ value = $value }"
                                [void](Set-SetupSolutionCheckerSetting -Settings $settings -Key 'ruleLevelOverride' -Value $parsed.value)
                            }
                            catch {
                                Write-Host "The rule level overrides could not be read as a PowerShell data value: $($_.Exception.Message) The setting was not changed." -ForegroundColor Yellow
                            }
                        }
                    }
                }
                else {
                    $settings.Remove('ruleLevelOverride')
                }
            }
            'MaxParallel' {
                $value = Read-TextWithDefault `
                    -Prompt 'Maximum concurrent solution checks (1 through 8)' `
                    -DefaultValue ([string]$effective.maxParallel) `
                    -AllowEmpty `
                    -PromptGuidanceLines @('Leave empty to use the shipped default of 4.') `
                    -PromptGuidanceDocRelativePath $HelpDocRelativePath `
                    -PromptGuidanceRef $HelpRef
                if ($null -ne $value) {
                    if ([string]::IsNullOrWhiteSpace($value)) {
                        $settings.Remove('maxParallel')
                    }
                    else {
                        $parsedLimit = 0
                        if ([int]::TryParse([string]$value, [ref]$parsedLimit)) {
                            [void](Set-SetupSolutionCheckerSetting -Settings $settings -Key 'maxParallel' -Value $parsedLimit)
                        }
                        else {
                            Write-Host "'$value' is not a whole number. The setting was not changed." -ForegroundColor Yellow
                        }
                    }
                }
            }
            'Reset' {
                $settings = [ordered]@{}
            }
            'Done' {
                return $settings
            }
        }
    }
}

function Show-SetupSolutionCheckerSettings {
    <#
    .SYNOPSIS
        Renders the effective checker settings and per-solution overrides.
    .DESCRIPTION
        Used by the setup preview summary so reviewers see how global values and
        overrides combine before applying. The browser host receives a table block;
        the console renders the same rows through Spectre.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Renders the effective settings collection as one table.')]
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][System.Collections.IDictionary]$GlobalSettings,
        [Parameter()][AllowNull()][object[]]$SolutionEntries = @()
    )

    $rows = [System.Collections.Generic.List[object]]::new()
    $globalEffective = Get-SolutionCheckerEffectiveSettings -Global $GlobalSettings
    foreach ($key in @('enabled', 'geo', 'failThreshold', 'ruleSet', 'excludedFiles', 'ruleLevelOverride', 'maxParallel')) {
        $rows.Add(@('Global', $key, (Format-SolutionCheckerSettingValue -Name $key -Value $globalEffective[$key])))
    }
    foreach ($entry in @($SolutionEntries)) {
        if ($null -eq $entry) { continue }
        $name = Get-SetupSolutionIdentity -Solution $entry
        if ([string]::IsNullOrWhiteSpace($name)) { continue }
        $override = Get-SolutionCheckerExplicitSettings -SolutionCheck (Get-OptionalObjectPropertyValue -InputObject $entry -PropertyName 'solutionCheck')
        $effective = Get-SolutionCheckerEffectiveSettings -Global $GlobalSettings -Override $override
        $state = if ($override.Count -eq 0) { 'inherits global' } else { 'override' }
        $rows.Add(@($name, 'state', $state))
        $rows.Add(@($name, 'effective', "enabled=$($effective.enabled); geo=$($effective.geo); threshold=$($effective.failThreshold); ruleSet=$($effective.ruleSet); maxParallel=$($effective.maxParallel)"))
    }

    $heading = 'Effective Solution Checker configuration'
    if ($null -ne (Get-SetupWebHost)) {
        Add-SetupWebContentBlock -Block ([ordered]@{
                type    = 'table'
                heading = $heading
                columns = @('Scope', 'Setting', 'Value')
                rows    = @($rows)
            })
        Write-Host $heading -ForegroundColor Green
        foreach ($row in $rows) { Write-Host ("  {0} | {1} | {2}" -f $row[0], $row[1], $row[2]) }
        return
    }

    [Spectre.Console.AnsiConsole]::MarkupLine("[bold green]$heading[/]")
    $table = New-SpectreTable -Columns @('Scope', 'Setting', 'Value')
    foreach ($row in $rows) { Add-SpectreTableRow -Table $table -Cells $row }
    [Spectre.Console.AnsiConsole]::Write($table)
}

function Set-AlmConfigSolutionCheckerInFile {
    <#
    .SYNOPSIS
        Writes the global Solution Checker settings while preserving other configuration.
    .DESCRIPTION
        Every supported global key is written with its effective value, so the caller
        can pass shipped defaults for a reset. Missing keys are inserted after the last
        supported key that already exists, before any trailing comments, so a template's
        documented examples stay below the values. Unknown keys and comments are kept
        through AST extents. A missing solutionCheck block is inserted before the root
        hashtable closes. ShouldProcess rejection returns false before I/O. Missing files
        require CreateIfMissing and use an existing template or a minimal root hashtable.
        Parse or shape errors throw. Returns whether the text changed.
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory)][string]$ConfigPath,
        [Parameter(Mandatory)][System.Collections.IDictionary]$Settings,
        [Parameter()][switch]$CreateIfMissing,
        [Parameter()][string]$TemplatePath
    )

    if (-not $PSCmdlet.ShouldProcess($ConfigPath, 'Update solution checker configuration')) { return $false }

    if (-not (Test-Path -LiteralPath $ConfigPath)) {
        if (-not $CreateIfMissing) {
            throw "alm-config.psd1 not found: $ConfigPath"
        }
        if (-not [string]::IsNullOrWhiteSpace($TemplatePath) -and (Test-Path -LiteralPath $TemplatePath)) {
            Copy-Item -LiteralPath $TemplatePath -Destination $ConfigPath -Force
        }
        else {
            Set-Content -LiteralPath $ConfigPath -Value "@{`n}`n" -NoNewline
        }
    }

    $configContent = Get-Content -LiteralPath $ConfigPath -Raw
    $effectiveSettings = Get-SolutionCheckerEffectiveSettings -Global $Settings
    $tokens = $null
    $parseErrors = $null
    $ast = [System.Management.Automation.Language.Parser]::ParseInput($configContent, [ref]$tokens, [ref]$parseErrors)
    if ($parseErrors -and $parseErrors.Count -gt 0) {
        throw "Could not parse existing alm-config.psd1 '$ConfigPath': $($parseErrors[0].Message)"
    }
    $rootHashtable = $ast.Find({
            param($node)
            $node -is [System.Management.Automation.Language.HashtableAst]
        }, $false)
    if (-not $rootHashtable) {
        throw "Could not find the root hashtable in '$ConfigPath'."
    }

    $lineEnding = if ($configContent -match "`r`n") { "`r`n" } else { "`n" }
    $keyNames = @($effectiveSettings.Keys)
    $solutionCheckEntry = $rootHashtable.KeyValuePairs | Where-Object {
        [string]$_.Item1.SafeGetValue() -ieq 'solutionCheck'
    } | Select-Object -First 1

    if (-not $solutionCheckEntry) {
        $blockLines = @('@{')
        foreach ($key in $keyNames) {
            $blockLines += "        $key = $(ConvertTo-SetupPowerShellDataLiteral -Value $effectiveSettings[$key] -Indent 8)"
        }
        $blockLines += '    }'
        $insertOffset = $rootHashtable.Extent.EndOffset - 1
        $prefix = if ($insertOffset -gt 0 -and $configContent.Substring(0, $insertOffset).EndsWith($lineEnding)) { '' } else { $lineEnding }
        $replacement = [pscustomobject]@{
            Start = $insertOffset
            End   = $insertOffset
            Text  = "$prefix    solutionCheck = $($blockLines -join $lineEnding)$lineEnding"
        }
        $updatedContent = $configContent.Substring(0, $replacement.Start) + $replacement.Text + $configContent.Substring($replacement.End)
    }
    else {
        $solutionCheckHashtable = $solutionCheckEntry.Item2.Find({
                param($node)
                $node -is [System.Management.Automation.Language.HashtableAst]
            }, $false)
        if (-not $solutionCheckHashtable) {
            $blockLines = @('@{')
            foreach ($key in $keyNames) {
                $blockLines += "        $key = $(ConvertTo-SetupPowerShellDataLiteral -Value $effectiveSettings[$key] -Indent 8)"
            }
            $blockLines += '    }'
            $updatedContent = $configContent.Substring(0, $solutionCheckEntry.Item2.Extent.StartOffset) +
                ($blockLines -join $lineEnding) +
                $configContent.Substring($solutionCheckEntry.Item2.Extent.EndOffset)
        }
        else {
            # Existing values are replaced in place so their comments survive. Missing
            # keys go after the last supported key so they stay before template examples.
            $replacements = [System.Collections.Generic.List[object]]::new()
            $existingEntries = @{}
            $anchorEnd = -1
            foreach ($pair in $solutionCheckHashtable.KeyValuePairs) {
                $pairName = [string]$pair.Item1.SafeGetValue()
                foreach ($key in $keyNames) {
                    if ($pairName -ieq $key) {
                        $existingEntries[$key] = $pair
                        if ($pair.Item2.Extent.EndOffset -gt $anchorEnd) {
                            $anchorEnd = $pair.Item2.Extent.EndOffset
                        }
                        break
                    }
                }
            }
            $missingInsertions = @()
            foreach ($key in $keyNames) {
                $literal = ConvertTo-SetupPowerShellDataLiteral -Value $effectiveSettings[$key] -Indent 8
                if ($existingEntries.ContainsKey($key)) {
                    $valueExtent = $existingEntries[$key].Item2.Extent
                    $replacements.Add([pscustomobject]@{
                            Start = $valueExtent.StartOffset
                            End   = $valueExtent.EndOffset
                            Text  = $literal
                        })
                }
                else {
                    $missingInsertions += "$lineEnding        $key = $literal"
                }
            }
            if ($missingInsertions.Count -gt 0) {
                if ($solutionCheckHashtable.Extent.Text -notmatch "`n") {
                    # A single-line block gets a multiline tail so new keys and the
                    # closing brace each start on their own line.
                    $insertOffset = $solutionCheckHashtable.Extent.EndOffset - 1
                    $replacements.Add([pscustomobject]@{
                            Start = $insertOffset
                            End   = $insertOffset
                            Text  = (($missingInsertions -join '') + "$lineEnding    ")
                        })
                }
                else {
                    # Multiline blocks keep trailing template comments below the keys.
                    $insertOffset = if ($anchorEnd -ge 0) { $anchorEnd } else { $solutionCheckHashtable.Extent.StartOffset + 2 }
                    $replacements.Add([pscustomobject]@{
                            Start = $insertOffset
                            End   = $insertOffset
                            Text  = ($missingInsertions -join '')
                        })
                }
            }

            $updatedContent = $configContent
            foreach ($replacement in @($replacements | Sort-Object Start -Descending)) {
                $updatedContent = $updatedContent.Substring(0, $replacement.Start) + $replacement.Text + $updatedContent.Substring($replacement.End)
            }
        }
    }

    if ($updatedContent -ne $configContent) {
        Set-Content -LiteralPath $ConfigPath -Value $updatedContent -NoNewline
        return $true
    }
    return $false
}

function Set-AlmConfigBuildValidationBaselineReleaseInFile {
    <#
    .SYNOPSIS
        Inserts or updates buildValidation.baselineRelease while retaining sibling settings.
    .PARAMETER BaselineRelease
        Literal selector text; empty is allowed and quotes are escaped. No selector
        resolution or validation occurs here.
    .DESCRIPTION
        Parses source without execution and edits AST extents. Existing buildValidation
        must contain a hashtable. Missing files require CreateIfMissing and use an
        existing template or a minimal root. ShouldProcess rejection returns false
        before I/O; parse/shape errors throw. Returns text-change status after any
        creation, not file-creation status. Writes are not transactional.
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory)][string]$ConfigPath,
        [Parameter(Mandatory)][AllowEmptyString()][string]$BaselineRelease,
        [Parameter()][switch]$CreateIfMissing,
        [Parameter()][string]$TemplatePath
    )

    if (-not $PSCmdlet.ShouldProcess($ConfigPath, 'Update BUILD validation baseline')) { return $false }

    if (-not (Test-Path -LiteralPath $ConfigPath)) {
        if (-not $CreateIfMissing) {
            throw "alm-config.psd1 not found: $ConfigPath"
        }

        if (-not [string]::IsNullOrWhiteSpace($TemplatePath) -and (Test-Path -LiteralPath $TemplatePath)) {
            Copy-Item -LiteralPath $TemplatePath -Destination $ConfigPath -Force
        }
        else {
            Set-Content -LiteralPath $ConfigPath -Value "@{`n}`n" -NoNewline
        }
    }

    $configContent = Get-Content -LiteralPath $ConfigPath -Raw
    $escapedBaselineRelease = $BaselineRelease.Replace("'", "''")
    $baselineBlock = "@{`n        baselineRelease = '$escapedBaselineRelease'`n    }"

    $tokens = $null
    $parseErrors = $null
    $ast = [System.Management.Automation.Language.Parser]::ParseInput($configContent, [ref]$tokens, [ref]$parseErrors)
    if ($parseErrors -and $parseErrors.Count -gt 0) {
        throw "Could not parse existing alm-config.psd1 '$ConfigPath': $($parseErrors[0].Message)"
    }

    $rootHashtable = $ast.Find({
        param($node)
        $node -is [System.Management.Automation.Language.HashtableAst]
    }, $false)

    if (-not $rootHashtable) {
        throw "Could not find the root hashtable in '$ConfigPath'."
    }

    $buildValidationEntry = $rootHashtable.KeyValuePairs | Where-Object {
        $keyText = $_.Item1.Extent.Text.Trim()
        $keyText -in @('buildValidation', "'buildValidation'", '"buildValidation"')
    } | Select-Object -First 1

    if ($buildValidationEntry) {
        $buildValidationHashtable = $buildValidationEntry.Item2.Find({
            param($node)
            $node -is [System.Management.Automation.Language.HashtableAst]
        }, $false)
        if (-not $buildValidationHashtable) {
            throw "The buildValidation setting in '$ConfigPath' must be a hashtable."
        }

        $baselineEntry = $buildValidationHashtable.KeyValuePairs | Where-Object {
            $keyText = $_.Item1.Extent.Text.Trim()
            $keyText -in @('baselineRelease', "'baselineRelease'", '"baselineRelease"')
        } | Select-Object -First 1

        if ($baselineEntry) {
            $valueExtent = $baselineEntry.Item2.Extent
            $updatedContent = $configContent.Substring(0, $valueExtent.StartOffset) + "'$escapedBaselineRelease'" + $configContent.Substring($valueExtent.EndOffset)
        }
        else {
            $insertOffset = $buildValidationHashtable.Extent.EndOffset - 1
            $lineEnding = if ($configContent -match "`r`n") { "`r`n" } else { "`n" }
            $insertText = "$lineEnding        baselineRelease = '$escapedBaselineRelease'$lineEnding    "
            $updatedContent = $configContent.Substring(0, $insertOffset) + $insertText + $configContent.Substring($insertOffset)
        }
    }
    else {
        $insertOffset = $rootHashtable.Extent.EndOffset - 1
        $lineEnding = if ($configContent -match "`r`n") { "`r`n" } else { "`n" }
        $insertText = "$lineEnding    buildValidation = $baselineBlock$lineEnding"
        $updatedContent = $configContent.Substring(0, $insertOffset) + $insertText + $configContent.Substring($insertOffset)
    }

    $hasChanges = ($updatedContent -ne $configContent)
    if ($hasChanges) {
        Set-Content -LiteralPath $ConfigPath -Value $updatedContent -NoNewline
    }

    return $hasChanges
}

function ConvertTo-SetupPowerShellDataLiteral {
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter()][AllowNull()][object]$Value,
        [Parameter()][int]$Indent = 0
    )

    if ($null -eq $Value) {
        return '$null'
    }

    if ($Value -is [string]) {
        return "'" + $Value.Replace("'", "''") + "'"
    }

    if ($Value -is [bool]) {
        return $(if ($Value) { '$true' } else { '$false' })
    }

    if ($Value -is [scriptblock]) {
        # Imported PSD1 scriptblocks stringify to their original data-file source,
        # including braces. In-memory scriptblocks stringify to the body alone.
        $scriptText = $Value.ToString().Trim()
        if (-not ($scriptText.StartsWith('{') -and $scriptText.EndsWith('}'))) {
            return "{$scriptText}"
        }
        return $scriptText
    }

    if ($Value -is [System.Collections.IDictionary]) {
        if ($Value.Count -eq 0) {
            return '@{}'
        }

        $lineEnding = [Environment]::NewLine
        $childIndent = $Indent + 4
        $childPrefix = ' ' * $childIndent
        $lines = @('@{')
        # Imported PSD1 maps are unordered hashtables whose enumeration order can vary
        # between processes. Sort those keys so generated text is stable; ordered maps
        # already carry an intentional key order and keep it. PSD1 keys are strings, so
        # reject other key types rather than changing their type or colliding with an
        # existing string key when the data is imported again.
        [object[]]$keys = @($Value.Keys)
        foreach ($key in $keys) {
            if ($key -isnot [string]) {
                throw "Unsupported ALM configuration data key type '$($key.GetType().FullName)'. Dictionary keys must be strings."
            }
        }
        if ($Value -isnot [System.Collections.Specialized.OrderedDictionary]) {
            $sortKeys = [string[]]@($keys | ForEach-Object { [string]$_ })
            [Array]::Sort($sortKeys, $keys, [System.StringComparer]::OrdinalIgnoreCase)
        }
        foreach ($key in $keys) {
            $escapedKey = ([string]$key).Replace("'", "''")
            $serializedValue = ConvertTo-SetupPowerShellDataLiteral -Value $Value[$key] -Indent $childIndent
            $lines += "$childPrefix'$escapedKey' = $serializedValue"
        }
        $lines += (' ' * $Indent) + '}'
        return ($lines -join $lineEnding)
    }

    if ($Value -is [System.Array] -or $Value -is [System.Collections.IList]) {
        $items = @($Value)
        if ($items.Count -eq 0) {
            return '@()'
        }

        $lineEnding = [Environment]::NewLine
        $childIndent = $Indent + 4
        $childPrefix = ' ' * $childIndent
        $lines = @('@(')
        foreach ($item in $items) {
            $lines += $childPrefix + (ConvertTo-SetupPowerShellDataLiteral -Value $item -Indent $childIndent)
        }
        $lines += (' ' * $Indent) + ')'
        return ($lines -join $lineEnding)
    }

    if ($Value -is [byte] -or $Value -is [int16] -or $Value -is [int32] -or $Value -is [int64] -or $Value -is [decimal]) {
        return ([System.IFormattable]$Value).ToString($null, [System.Globalization.CultureInfo]::InvariantCulture)
    }

    throw "Unsupported ALM configuration data value type '$($Value.GetType().FullName)'."
}
