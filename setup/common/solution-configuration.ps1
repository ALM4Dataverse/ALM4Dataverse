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
    $managedIdentityCount = @((Get-OptionalObjectPropertyValue -InputObject $Entry -PropertyName 'managedIdentities') |
            Where-Object { $null -ne $_ }).Count
    $managedIdentitiesSupported = Test-SetupVersionCapabilitySupported -Capability 'managed-identities'
    $unmanagedCleanupSupported = Test-SetupVersionCapabilitySupported -Capability 'unmanaged-cleanup'
    $unmanagedCleanup = [string](Get-OptionalObjectPropertyValue -InputObject $Entry -PropertyName 'unmanagedCleanup')
    if ([string]::IsNullOrWhiteSpace($unmanagedCleanup)) {
        $unmanagedCleanup = 'Remove'
    }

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
        if ($managedIdentitiesSupported -and $managedIdentityCount -gt 0) {
            $parts += "managed identities: $managedIdentityCount"
        }
        if ($checkText -ne 'default') {
            $parts += "check: $checkText"
        }
        if ($unmanagedCleanupSupported -and $unmanagedCleanup -ne 'Remove') {
            $parts += "cleanup: $unmanagedCleanup"
        }
        return $parts -join '; '
    }

    $parts = @(
        $(if ($deployUnmanaged) { 'unmanaged' } else { 'managed' })
        "service account: $(if ([string]::IsNullOrWhiteSpace($serviceAccountKey)) { 'default' } else { $serviceAccountKey })"
        "code apps: $($codeApps.Count)"
        "code sites: $($codeSites.Count)"
        "publish: $publishMethod"
    )
    if ($managedIdentitiesSupported) {
        $parts += "managed identities: $managedIdentityCount"
    }
    $parts += "check: $checkText"
    if ($unmanagedCleanupSupported) {
        $parts += "unmanaged cleanup: $unmanagedCleanup"
    }
    return $parts -join '; '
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
    param(
        [Parameter()][AllowNull()]$Entry,
        [Parameter()][int]$ManagedIdentityWarningCount = 0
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
    $managedIdentityCount = @((Get-OptionalObjectPropertyValue -InputObject $Entry -PropertyName 'managedIdentities') |
            Where-Object { $null -ne $_ }).Count
    $unmanagedCleanup = [string](Get-OptionalObjectPropertyValue -InputObject $Entry -PropertyName 'unmanagedCleanup')
    if ([string]::IsNullOrWhiteSpace($unmanagedCleanup)) {
        $unmanagedCleanup = 'Remove'
    }

    $items = @(
        "Deploy unmanaged package: $(if ($deployUnmanaged) { 'true' } else { 'false' })"
        "Service account config key: $(if ([string]::IsNullOrWhiteSpace($serviceAccountKey)) { 'default' } else { $serviceAccountKey })"
        "Code app paths: $(if ($codeApps.Count -eq 0) { 'none' } else { $codeApps -join ', ' })"
        "Code app publish method: $publishMethod"
        "Code site paths: $(if ($codeSites.Count -eq 0) { 'none' } else { $codeSites -join ', ' })"
    )
    if (Test-SetupVersionCapabilitySupported -Capability 'managed-identities') {
        $items += "Managed identities: $managedIdentityCount$(if ($ManagedIdentityWarningCount -gt 0) { " ($ManagedIdentityWarningCount warning(s))" })"
    }
    $items += "Solution check override: $checkText"
    if (Test-SetupVersionCapabilitySupported -Capability 'unmanaged-cleanup') {
        $items += "Unmanaged cleanup: $unmanagedCleanup"
    }
    return @($items)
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

function Test-SetupManagedIdentityIdentifierShape {
    <#
    .SYNOPSIS
        Returns whether a managed identity ID is a GUID or one environment placeholder.
    .DESCRIPTION
        Setup writes the same contract the runtime accepts. A placeholder is a single
        $(NAME) token so the deployment value remains a plain GUID after expansion.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter()][AllowNull()][AllowEmptyString()][string]$Value
    )

    if ([string]::IsNullOrWhiteSpace($Value)) {
        return $false
    }
    $parsedGuid = [guid]::Empty
    if ([guid]::TryParse($Value, [ref]$parsedGuid)) {
        return $true
    }
    return $Value -match '^\$\([A-Za-z_][A-Za-z0-9_]*\)$'
}

function Get-SetupManagedIdentityPlaceholderName {
    <#
    .SYNOPSIS
        Returns the environment variable name from a single $(NAME) placeholder.
    .PARAMETER Value
        Configured application or tenant ID value.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter()][AllowNull()][AllowEmptyString()][string]$Value
    )

    if ([string]::IsNullOrWhiteSpace($Value)) {
        return ''
    }
    $placeholder = [regex]::Match($Value, '^\$\((?<name>[A-Za-z_][A-Za-z0-9_]*)\)$')
    if ($placeholder.Success) {
        return $placeholder.Groups['name'].Value
    }
    return ''
}

function Get-SetupManagedIdentityXmlChildValue {
    <#
    .SYNOPSIS
        Returns a direct child element's trimmed text from a solution XML component.
    .PARAMETER Element
        Parent XML element.
    .PARAMETER LocalName
        Case-insensitive child element name.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][System.Xml.XmlNode]$Element,
        [Parameter(Mandatory)][string]$LocalName
    )

    foreach ($child in @($Element.ChildNodes)) {
        if ($child.NodeType -eq [System.Xml.XmlNodeType]::Element -and $child.LocalName -ieq $LocalName) {
            return ([string]$child.InnerText).Trim()
        }
    }
    return ''
}

function ConvertTo-SetupManagedIdentityGuidString {
    <#
    .SYNOPSIS
        Normalizes a solution component GUID for comparison.
    .PARAMETER Value
        GUID object, braced string or plain string.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter()][AllowNull()]$Value
    )

    if ($null -eq $Value) {
        return ''
    }
    $parsedGuid = [guid]::Empty
    if ([guid]::TryParse([string]$Value, [ref]$parsedGuid)) {
        return $parsedGuid.ToString()
    }
    return ([string]$Value).Trim()
}

function Get-SetupManagedIdentitySource {
    <#
    .SYNOPSIS
        Reads managed identity records and component bindings from an unpacked solution.
    .DESCRIPTION
        Setup reads the exported source, not a live environment, so it can warn before
        BUILD. The function only reads XML files under solutions/<name> and never
        executes solution content.
    .PARAMETER SolutionName
        Solution unique name.
    .PARAMETER RepositoryRoot
        Setup working tree root.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][string]$SolutionName,
        [Parameter(Mandatory)][string]$RepositoryRoot
    )

    $solutionRoot = Join-Path $RepositoryRoot "solutions/$SolutionName"
    $records = [System.Collections.Generic.List[object]]::new()
    $components = [System.Collections.Generic.List[object]]::new()
    if (-not (Test-Path -LiteralPath $solutionRoot -PathType Container)) {
        return [pscustomobject]@{
            Exists     = $false
            Path       = $solutionRoot
            Records    = @()
            Components = @()
        }
    }

    $solutionDirectories = @(Get-ChildItem -LiteralPath $solutionRoot -Directory -ErrorAction SilentlyContinue)
    $identityDirectory = $solutionDirectories | Where-Object { $_.Name -ieq 'managedidentities' } | Select-Object -First 1
    $packageDirectory = $solutionDirectories | Where-Object { $_.Name -ieq 'pluginpackages' } | Select-Object -First 1
    $assemblyDirectory = $solutionDirectories | Where-Object { $_.Name -ieq 'PluginAssemblies' } | Select-Object -First 1

    if ($null -ne $identityDirectory) {
        foreach ($file in @(Get-ChildItem -LiteralPath $identityDirectory.FullName -File -Filter '*.meta.xml' -ErrorAction SilentlyContinue)) {
            try {
                [xml]$document = Get-Content -LiteralPath $file.FullName -Raw
            }
            catch {
                continue
            }
            $root = $document.DocumentElement
            if ($null -eq $root -or $root.LocalName -ine 'managedidentity') {
                continue
            }
            $records.Add([pscustomobject]@{
                    Name     = Get-SetupManagedIdentityXmlChildValue -Element $root -LocalName 'name'
                    Id       = ConvertTo-SetupManagedIdentityGuidString -Value $root.GetAttribute('managedidentityid')
                    FilePath = $file.FullName
                })
        }
    }

    foreach ($file in @(if ($null -ne $packageDirectory) { Get-ChildItem -LiteralPath $packageDirectory.FullName -Recurse -File -Filter 'pluginpackage.xml' -ErrorAction SilentlyContinue })) {
        try {
            [xml]$document = Get-Content -LiteralPath $file.FullName -Raw
        }
        catch {
            continue
        }
        $root = $document.DocumentElement
        if ($null -eq $root -or $root.LocalName -ine 'pluginpackage') {
            continue
        }
        $packageName = $root.GetAttribute('uniquename')
        if ([string]::IsNullOrWhiteSpace($packageName)) {
            $packageName = Get-SetupManagedIdentityXmlChildValue -Element $root -LocalName 'uniquename'
        }
        if ([string]::IsNullOrWhiteSpace($packageName)) {
            $packageName = Get-SetupManagedIdentityXmlChildValue -Element $root -LocalName 'name'
        }
        $identityNode = $root.SelectSingleNode(".//*[local-name()='managedidentityid']")
        $identityId = if ($null -ne $identityNode) { ([string]$identityNode.InnerText).Trim() } else { '' }
        $components.Add([pscustomobject]@{
                Type       = 'PluginPackage'
                Name       = $packageName
                SimpleName = $packageName
                IdentityId = ConvertTo-SetupManagedIdentityGuidString -Value $identityId
            })
    }

    foreach ($file in @(if ($null -ne $assemblyDirectory) { Get-ChildItem -LiteralPath $assemblyDirectory.FullName -Recurse -File -Filter '*.data.xml' -ErrorAction SilentlyContinue })) {
        try {
            [xml]$document = Get-Content -LiteralPath $file.FullName -Raw
        }
        catch {
            continue
        }
        $root = $document.DocumentElement
        if ($null -eq $root -or $root.LocalName -ine 'PluginAssembly') {
            continue
        }
        $fullName = $root.GetAttribute('FullName')
        $simpleName = if ([string]::IsNullOrWhiteSpace($fullName)) { '' } else { ($fullName -split ',')[0].Trim() }
        if ([string]::IsNullOrWhiteSpace($simpleName)) {
            $fileName = Get-SetupManagedIdentityXmlChildValue -Element $root -LocalName 'FileName'
            if (-not [string]::IsNullOrWhiteSpace($fileName)) {
                $simpleName = [System.IO.Path]::GetFileNameWithoutExtension($fileName)
            }
        }
        $components.Add([pscustomobject]@{
                Type       = 'PluginAssembly'
                Name       = $fullName
                SimpleName = $simpleName
                IdentityId = ConvertTo-SetupManagedIdentityGuidString -Value (Get-SetupManagedIdentityXmlChildValue -Element $root -LocalName 'ManagedIdentityId')
            })
    }

    return [pscustomobject]@{
        Exists     = $true
        Path       = $solutionRoot
        Records    = @($records.ToArray())
        Components = @($components.ToArray())
    }
}

function Get-SetupManagedIdentityEnvironmentNames {
    <#
    .SYNOPSIS
        Returns the environment names that need managed identity deployment values.
    .DESCRIPTION
        Prefers environment names supplied by the wizard state. Otherwise reads the
        configured branch development and deployment environments from the working
        tree's alm-config.psd1. Returns an empty array when none are configured.
    .PARAMETER RepositoryRoot
        Setup working tree root.
    .PARAMETER EnvironmentNames
        Optional environment names from the current wizard state.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Returns the environment name collection.')]
    [CmdletBinding()]
    [OutputType([string[]])]
    param(
        [Parameter(Mandatory)][string]$RepositoryRoot,
        [Parameter()][AllowEmptyCollection()][string[]]$EnvironmentNames = @()
    )

    $names = [System.Collections.Generic.List[string]]::new()
    $seen = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    foreach ($name in @($EnvironmentNames)) {
        $trimmedName = ([string]$name).Trim()
        if (-not [string]::IsNullOrWhiteSpace($trimmedName) -and $seen.Add($trimmedName)) {
            $names.Add($trimmedName)
        }
    }

    if ($names.Count -eq 0) {
        $configPath = Join-Path $RepositoryRoot 'alm-config.psd1'
        if (Test-Path -LiteralPath $configPath -PathType Leaf) {
            try {
                $configuration = Import-PowerShellDataFile -LiteralPath $configPath
            }
            catch {
                $configuration = $null
            }
            if ($configuration -is [System.Collections.IDictionary] -and
                $configuration.Contains('branches') -and
                $configuration['branches'] -is [System.Collections.IDictionary]) {
                foreach ($branch in $configuration['branches'].Values) {
                    if ($branch -isnot [System.Collections.IDictionary]) {
                        continue
                    }
                    if ($branch.Contains('developmentEnvironment')) {
                        $developmentEnvironment = ([string]$branch['developmentEnvironment']).Trim()
                        if (-not [string]::IsNullOrWhiteSpace($developmentEnvironment) -and $seen.Add($developmentEnvironment)) {
                            $names.Add($developmentEnvironment)
                        }
                    }
                    if ($branch.Contains('deploymentEnvironments')) {
                        foreach ($environment in @($branch['deploymentEnvironments'])) {
                            $environmentName = ([string]$environment).Trim()
                            if (-not [string]::IsNullOrWhiteSpace($environmentName) -and $seen.Add($environmentName)) {
                                $names.Add($environmentName)
                            }
                        }
                    }
                }
            }
        }
    }

    return [string[]]@($names.ToArray())
}

function Get-SetupManagedIdentityDiagnostics {
    <#
    .SYNOPSIS
        Returns actionable setup warnings for one solution's managed identities.
    .DESCRIPTION
        Checks required environment variables, literal shared identities, an error FIC
        check without a certificate, records missing from the solution source,
        unbound components, and source identities with no configuration entry.
        These are setup guidance only; the runtime remains the authoritative validator.
    .PARAMETER SolutionName
        Solution unique name.
    .PARAMETER SolutionEntry
        Editable solution configuration entry.
    .PARAMETER RepositoryRoot
        Setup working tree root.
    .PARAMETER EnvironmentNames
        Optional environment names from the current wizard state.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Returns the diagnostic collection for one solution.')]
    [CmdletBinding()]
    [OutputType([object[]])]
    param(
        [Parameter(Mandatory)][string]$SolutionName,
        [Parameter(Mandatory)][System.Collections.IDictionary]$SolutionEntry,
        [Parameter(Mandatory)][string]$RepositoryRoot,
        [Parameter()][AllowEmptyCollection()][string[]]$EnvironmentNames = @()
    )

    $diagnostics = [System.Collections.Generic.List[object]]::new()
    $addDiagnostic = {
        param([string]$Severity, [string]$Code, [string]$IdentityName, [string]$Message)
        $diagnostics.Add([pscustomobject]@{
                Severity     = $Severity
                Code         = $Code
                SolutionName = $SolutionName
                IdentityName = $IdentityName
                Message      = $Message
            })
    }

    $hasSetting = $SolutionEntry.Contains('managedIdentities') -and $null -ne $SolutionEntry['managedIdentities']
    $identities = @()
    if ($hasSetting) {
        $identities = @($SolutionEntry['managedIdentities'] | Where-Object { $_ -is [System.Collections.IDictionary] })
    }
    $source = Get-SetupManagedIdentitySource -SolutionName $SolutionName -RepositoryRoot $RepositoryRoot
    $environmentNameList = @(Get-SetupManagedIdentityEnvironmentNames -RepositoryRoot $RepositoryRoot -EnvironmentNames $EnvironmentNames)
    $targetText = if ($environmentNameList.Count -gt 0) { $environmentNameList -join ', ' } else { 'every deployment environment' }
    $requiredVariables = [ordered]@{}
    $configuredNames = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)

    if ($source.Exists -and @($source.Records).Count -gt 0) {
        $recordNames = @($source.Records | ForEach-Object { $_.Name } | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
        if (-not $SolutionEntry.Contains('managedIdentities') -or $null -eq $SolutionEntry['managedIdentities']) {
            & $addDiagnostic 'Warning' 'ManagedIdentitySettingMissing' '' "Solution '$SolutionName' contains managed identity '$($recordNames -join ''', ''')' but managedIdentities is not configured. Add an entry or set managedIdentities = @() to assert none."
        }
        elseif ($identities.Count -eq 0) {
            & $addDiagnostic 'Warning' 'ManagedIdentityAssertionFailed' '' "managedIdentities asserts no identities, but the solution source contains '$($recordNames -join ''', ''')'. BUILD will fail."
        }
    }

    foreach ($identity in $identities) {
        $identityName = ([string](Get-OptionalObjectPropertyValue -InputObject $identity -PropertyName 'name')).Trim()
        $identityLabel = if ([string]::IsNullOrWhiteSpace($identityName)) { 'unnamed identity' } else { $identityName }
        if ([string]::IsNullOrWhiteSpace($identityName)) {
            & $addDiagnostic 'Warning' 'ManagedIdentityNameMissing' '' "A managedIdentities entry for solution '$SolutionName' has no name."
        }
        else {
            [void]$configuredNames.Add($identityName)
        }

        $applicationId = [string](Get-OptionalObjectPropertyValue -InputObject $identity -PropertyName 'applicationId')
        $tenantId = [string](Get-OptionalObjectPropertyValue -InputObject $identity -PropertyName 'tenantId')
        $certificatePath = [string](Get-OptionalObjectPropertyValue -InputObject $identity -PropertyName 'certificatePath')
        $checkMode = [string](Get-OptionalObjectPropertyValue -InputObject $identity -PropertyName 'federatedCredentialCheck')
        if ([string]::IsNullOrWhiteSpace($checkMode)) {
            $checkMode = 'warn'
        }
        $component = Get-OptionalObjectPropertyValue -InputObject $identity -PropertyName 'component'
        $componentType = if ($component -is [System.Collections.IDictionary]) {
            [string](Get-OptionalObjectPropertyValue -InputObject $component -PropertyName 'type')
        }
        else {
            ''
        }
        $componentName = if ($component -is [System.Collections.IDictionary]) {
            [string](Get-OptionalObjectPropertyValue -InputObject $component -PropertyName 'name')
        }
        else {
            ''
        }

        $parsedGuid = [guid]::Empty
        if ([guid]::TryParse($applicationId, [ref]$parsedGuid)) {
            & $addDiagnostic 'Warning' 'ManagedIdentitySharedApplicationId' $identityLabel "Managed identity '$identityLabel' uses a literal application ID. Every environment will use the same identity; use `$(VARIABLE_NAME)` for a separate identity per environment."
        }
        elseif (-not (Test-SetupManagedIdentityIdentifierShape -Value $applicationId)) {
            & $addDiagnostic 'Warning' 'ManagedIdentityApplicationIdInvalid' $identityLabel "Managed identity '$identityLabel' applicationId must be a GUID or a single `$(ENV_VAR)` placeholder."
        }

        if ($checkMode -eq 'error' -and [string]::IsNullOrWhiteSpace($certificatePath)) {
            & $addDiagnostic 'Warning' 'ManagedIdentityErrorCheckWithoutCertificate' $identityLabel "Managed identity '$identityLabel' uses federatedCredentialCheck = 'error' but has no certificatePath. Deployment will fail because the FIC cannot be computed or verified."
        }

        $applicationVariable = Get-SetupManagedIdentityPlaceholderName -Value $applicationId
        if (-not [string]::IsNullOrWhiteSpace($applicationVariable)) {
            if (-not $requiredVariables.Contains($applicationVariable)) {
                $requiredVariables[$applicationVariable] = [System.Collections.Generic.List[string]]::new()
            }
            $requiredVariables[$applicationVariable].Add($identityLabel)
        }
        $tenantVariable = if ([string]::IsNullOrWhiteSpace($tenantId)) {
            'AZURE_TENANT_ID'
        }
        else {
            Get-SetupManagedIdentityPlaceholderName -Value $tenantId
        }
        if (-not [string]::IsNullOrWhiteSpace($tenantVariable) -and $tenantVariable -ne 'AZURE_TENANT_ID') {
            if (-not $requiredVariables.Contains($tenantVariable)) {
                $requiredVariables[$tenantVariable] = [System.Collections.Generic.List[string]]::new()
            }
            $requiredVariables[$tenantVariable].Add($identityLabel)
        }

        if ($source.Exists -and -not [string]::IsNullOrWhiteSpace($identityName)) {
            $recordMatches = @($source.Records | Where-Object { $_.Name -ieq $identityName })
            if ($recordMatches.Count -eq 0) {
                & $addDiagnostic 'Warning' 'ManagedIdentityRecordMissing' $identityLabel "Managed identity '$identityLabel' is not in the solution source. Add the managedidentity record to solution '$SolutionName' in DEV and export again."
            }
            else {
                $identityId = [string]$recordMatches[0].Id
                $bound = @($source.Components | Where-Object { $_.IdentityId -eq $identityId })
                if (-not [string]::IsNullOrWhiteSpace($componentType)) {
                    $componentMatches = @($bound | Where-Object {
                            $_.Type -ieq $componentType -and
                            ($_.Name -ieq $componentName -or $_.SimpleName -ieq $componentName)
                        })
                    if ($componentMatches.Count -eq 0) {
                        & $addDiagnostic 'Warning' 'ManagedIdentityComponentUnbound' $identityLabel "Managed identity '$identityLabel' is not bound to $componentType '$componentName' in the solution source. Bind it in DEV and export again."
                    }
                    if ($componentType -ieq 'PluginPackage') {
                        $assemblyMatches = @($source.Components | Where-Object {
                                $_.Type -eq 'PluginAssembly' -and
                                $_.SimpleName -ieq $componentName -and
                                $_.IdentityId -eq $identityId
                            })
                        if ($assemblyMatches.Count -gt 0) {
                            & $addDiagnostic 'Warning' 'ManagedIdentityAssemblyBinding' $identityLabel "Managed identity '$identityLabel' is also bound to plug-in assembly '$componentName'. Keep the binding on the package; the link does not carry between component types."
                        }
                    }
                }
                elseif ($bound.Count -eq 0) {
                    & $addDiagnostic 'Warning' 'ManagedIdentityComponentUnbound' $identityLabel "Managed identity '$identityLabel' is not bound to any plug-in package or assembly in the solution source. Bind it in DEV and export again."
                }
            }
        }
    }

    if ($hasSetting -and $identities.Count -gt 0) {
        foreach ($record in @($source.Records)) {
            if (-not [string]::IsNullOrWhiteSpace($record.Name) -and -not $configuredNames.Contains($record.Name)) {
                & $addDiagnostic 'Warning' 'ManagedIdentityRecordUnconfigured' $record.Name "Solution '$SolutionName' contains managed identity '$($record.Name)' with no managedIdentities entry. Add one so deployment cannot use the development application ID."
            }
        }
    }

    if ($hasSetting -and $identities.Count -gt 0 -and -not $source.Exists) {
        & $addDiagnostic 'Warning' 'ManagedIdentitySourceMissing' '' "Solution source folder 'solutions/$SolutionName' was not found. Export the solution before BUILD."
    }

    foreach ($variableName in $requiredVariables.Keys) {
        $identityLabels = @($requiredVariables[$variableName] | Select-Object -Unique)
        $identityText = if ($identityLabels.Count -eq 1) {
            "managed identity '$($identityLabels[0])'"
        }
        else {
            "managed identities $(@($identityLabels | ForEach-Object { "'$_'" }) -join ', ')"
        }
        & $addDiagnostic 'Warning' 'ManagedIdentityEnvironmentVariable' ($identityLabels -join ', ') "Set $variableName in $targetText for $identityText."
    }

    return @($diagnostics.ToArray())
}

function Get-SetupManagedIdentityWarningSummary {
    <#
    .SYNOPSIS
        Returns a one-line managed identity warning for the setup map.
    .PARAMETER Solutions
        Selected solution entries.
    .PARAMETER RepositoryRoot
        Setup working tree root.
    .PARAMETER EnvironmentNames
        Optional environment names from the current wizard state.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter()][AllowEmptyCollection()][object[]]$Solutions = @(),
        [Parameter(Mandatory)][string]$RepositoryRoot,
        [Parameter()][AllowEmptyCollection()][string[]]$EnvironmentNames = @()
    )

    $warnings = [System.Collections.Generic.List[object]]::new()
    foreach ($solution in @($Solutions)) {
        if ($null -eq $solution) {
            continue
        }
        $solutionName = Get-SetupSolutionIdentity -Solution $solution
        if ([string]::IsNullOrWhiteSpace($solutionName)) {
            continue
        }
        foreach ($diagnostic in @(Get-SetupManagedIdentityDiagnostics -SolutionName $solutionName -SolutionEntry $solution -RepositoryRoot $RepositoryRoot -EnvironmentNames $EnvironmentNames | Where-Object { $_.Severity -eq 'Warning' })) {
            $warnings.Add($diagnostic)
        }
    }

    if ($warnings.Count -eq 0) {
        return ''
    }
    $environmentWarnings = @($warnings | Where-Object { $_.Code -eq 'ManagedIdentityEnvironmentVariable' })
    $primary = if ($environmentWarnings.Count -gt 0) { $environmentWarnings[0] } else { $warnings[0] }
    $suffix = if ($warnings.Count -gt 1) { " (+$($warnings.Count - 1) more)" } else { '' }
    return "Managed identity warnings: $($primary.Message)$suffix Open Advanced settings > Managed identities for details."
}

function Show-SetupManagedIdentityDiagnostics {
    <#
    .SYNOPSIS
        Renders managed identity setup warnings in the console or browser.
    .PARAMETER SolutionName
        Solution unique name used in the heading.
    .PARAMETER Diagnostics
        Output of Get-SetupManagedIdentityDiagnostics.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Renders the diagnostic collection for one solution.')]
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$SolutionName,
        [Parameter()][AllowEmptyCollection()][object[]]$Diagnostics = @()
    )

    $items = @($Diagnostics |
            Where-Object { $null -ne $_ } |
            Sort-Object -Property @{ Expression = { if ($_.Severity -eq 'Warning') { 0 } else { 1 } } }, IdentityName, Message)
    if ($items.Count -eq 0) {
        Write-Host "No managed identity warnings for '$SolutionName'." -ForegroundColor Green
        return
    }

    $rows = [System.Collections.Generic.List[object]]::new()
    foreach ($item in $items) {
        $rows.Add([string[]]@(
                [string]$item.Severity
                $(if ([string]::IsNullOrWhiteSpace([string]$item.IdentityName)) { '-' } else { [string]$item.IdentityName })
                [string]$item.Message
            ))
    }
    $rowArray = @($rows.ToArray())
    if ($null -ne (Get-SetupWebHost)) {
        Add-SetupWebContentBlock -Block ([ordered]@{
                type    = 'table'
                heading = "Managed identity warnings for '$SolutionName'"
                columns = @('Severity', 'Identity', 'Message')
                rows    = $rowArray
            })
        return
    }

    $table = New-SpectreTable -Columns @('Severity', 'Identity', 'Message')
    foreach ($row in $rowArray) {
        Add-SpectreTableRow -Table $table -Cells $row
    }
    [Spectre.Console.AnsiConsole]::Write($table)
}

function Read-SetupManagedIdentityEntry {
    <#
    .SYNOPSIS
        Edits one managed identity entry for a solution.
    .DESCRIPTION
        Prompts for the record name, per-environment application and tenant IDs, the
        optional public signing certificate, the bound component and the FIC check
        mode. Returns a new hashtable, or null when the caller should remove the entry.
    .PARAMETER Identity
        Existing editable entry, or a new entry with suggested defaults.
    .PARAMETER RepositoryRoot
        Repository root used to validate certificate paths.
    .PARAMETER SolutionName
        Solution unique name used in prompts and guidance.
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param(
        [Parameter(Mandatory)][System.Collections.IDictionary]$Identity,
        [Parameter(Mandatory)][string]$RepositoryRoot,
        [Parameter(Mandatory)][string]$SolutionName,
        [Parameter()][string]$HelpDocRelativePath = 'docs/config/alm-config.md',
        [Parameter()][string]$HelpRef
    )

    $name = [string](Get-OptionalObjectPropertyValue -InputObject $Identity -PropertyName 'name')
    $knownIdentityKeys = @(
        'name', 'applicationId', 'tenantId', 'certificatePath', 'certificateType',
        'version', 'component', 'federatedCredentialCheck'
    )
    $knownComponentKeys = @('type', 'name')
    $applicationId = [string](Get-OptionalObjectPropertyValue -InputObject $Identity -PropertyName 'applicationId')
    $tenantId = [string](Get-OptionalObjectPropertyValue -InputObject $Identity -PropertyName 'tenantId')
    if ([string]::IsNullOrWhiteSpace($tenantId)) {
        $tenantId = '$(AZURE_TENANT_ID)'
    }
    $certificatePath = [string](Get-OptionalObjectPropertyValue -InputObject $Identity -PropertyName 'certificatePath')
    $certificateType = [string](Get-OptionalObjectPropertyValue -InputObject $Identity -PropertyName 'certificateType')
    if ([string]::IsNullOrWhiteSpace($certificateType)) {
        $certificateType = 'TrustedIssuer'
    }
    $version = Get-OptionalObjectPropertyValue -InputObject $Identity -PropertyName 'version'
    $component = Get-OptionalObjectPropertyValue -InputObject $Identity -PropertyName 'component'
    $componentType = if ($null -ne $component) { [string](Get-OptionalObjectPropertyValue -InputObject $component -PropertyName 'type') } else { '' }
    $componentName = if ($null -ne $component) { [string](Get-OptionalObjectPropertyValue -InputObject $component -PropertyName 'name') } else { '' }
    $checkMode = [string](Get-OptionalObjectPropertyValue -InputObject $Identity -PropertyName 'federatedCredentialCheck')
    if ([string]::IsNullOrWhiteSpace($checkMode)) {
        $checkMode = 'warn'
    }

    while ($true) {
        $diagnosticEntry = @{
            name              = $SolutionName
            managedIdentities = @($Identity)
        }
        $diagnostics = @(Get-SetupManagedIdentityDiagnostics -SolutionName $SolutionName -SolutionEntry $diagnosticEntry -RepositoryRoot $RepositoryRoot)
        $warningCount = @($diagnostics | Where-Object { $_.Severity -eq 'Warning' }).Count
        $menuTitle = "Managed identity for solution '$SolutionName'"
        if ($warningCount -gt 0) {
            $menuTitle += " ($warningCount warning(s))"
        }
        $settingPairs = @(
            @{ Action = 'Name'; Label = 'Name'; Value = $(if ([string]::IsNullOrWhiteSpace($name)) { 'not set' } else { $name }) }
            @{ Action = 'ApplicationId'; Label = 'Application ID'; Value = $(if ([string]::IsNullOrWhiteSpace($applicationId)) { 'not set' } else { $applicationId }) }
            @{ Action = 'TenantId'; Label = 'Tenant ID'; Value = $tenantId }
            @{ Action = 'CertificatePath'; Label = 'Signing certificate'; Value = $(if ([string]::IsNullOrWhiteSpace($certificatePath)) { 'none' } else { $certificatePath }) }
            @{ Action = 'CertificateType'; Label = 'Certificate type'; Value = $certificateType }
            @{ Action = 'Version'; Label = 'Version'; Value = $(if ($null -eq $version) { 'keep solution value' } else { [string]$version }) }
            @{ Action = 'Component'; Label = 'Component'; Value = $(if ([string]::IsNullOrWhiteSpace($componentType)) { 'discover bound component' } else { "$componentType '$componentName'" }) }
            @{ Action = 'CheckMode'; Label = 'FIC check'; Value = $checkMode }
        )
        $menuItems = [System.Collections.Generic.List[string]]::new()
        $menuActions = [System.Collections.Generic.List[string]]::new()
        $formRows = [System.Collections.Generic.List[object]]::new()
        foreach ($setting in $settingPairs) {
            $menuItems.Add("$($setting.Label): $($setting.Value)")
            $menuActions.Add($setting.Action)
            $formRows.Add([pscustomobject]@{ Cells = @($setting.Label, $setting.Value) })
        }
        $actionStartIndex = $menuItems.Count
        foreach ($action in @(
                @{ Action = 'Review'; Label = 'Review required environment values and warnings' }
                @{ Action = 'Save'; Label = 'Save and return' }
                @{ Action = 'Remove'; Label = 'Remove this managed identity entry' }
            )) {
            $menuItems.Add($action.Label)
            $menuActions.Add($action.Action)
        }
        $selection = Select-FromMenu `
            -Title $menuTitle `
            -Items $menuItems.ToArray() `
            -MenuSections @(
                [pscustomobject]@{
                    Title      = 'Identity settings'
                    StartIndex = 0
                    ItemCount  = $formRows.Count
                    Layout     = 'Form'
                    Columns    = @('Setting', 'Value')
                    Rows       = $formRows.ToArray()
                }
                [pscustomobject]@{
                    Title      = 'Actions'
                    StartIndex = $actionStartIndex
                    ItemCount  = $menuActions.Count - $actionStartIndex
                    IsAction   = $true
                }
            ) `
            -PromptGuidanceLines @(
                'The managed identity record must already be a component of this solution in DEV.'
                'Use $(VARIABLE_NAME) for application and tenant IDs so each target environment supplies its own identity.'
                'The certificate is a public .cer/.crt/.der file used only to compute federated credential values.'
            ) `
            -PromptGuidanceDocRelativePath $HelpDocRelativePath `
            -PromptGuidanceRef $HelpRef
        if ($null -eq $selection) {
            return $Identity
        }

        switch ($menuActions[$selection]) {
            'Review' {
                Show-SetupManagedIdentityDiagnostics -SolutionName $SolutionName -Diagnostics $diagnostics
            }
            'Save' {
                if ([string]::IsNullOrWhiteSpace($name)) {
                    Write-Host 'A managed identity name is required. It must match the managedidentity record name in the solution.' -ForegroundColor Yellow
                    continue
                }
                if (-not (Test-SetupManagedIdentityIdentifierShape -Value $applicationId)) {
                    Write-Host 'The application ID must be a GUID or a single $(ENV_VAR) placeholder.' -ForegroundColor Yellow
                    continue
                }
                if (-not (Test-SetupManagedIdentityIdentifierShape -Value $tenantId)) {
                    Write-Host 'The tenant ID must be a GUID or a single $(ENV_VAR) placeholder.' -ForegroundColor Yellow
                    continue
                }
                if (-not [string]::IsNullOrWhiteSpace($certificatePath)) {
                    try {
                        $normalizedCertificatePath = Get-SetupComponentRelativePath -RepositoryRoot $RepositoryRoot -Path $certificatePath
                    }
                    catch {
                        Write-Host "The signing certificate path was not accepted: $($_.Exception.Message)" -ForegroundColor Yellow
                        continue
                    }
                    if ([string]::IsNullOrWhiteSpace($normalizedCertificatePath)) {
                        Write-Host 'The signing certificate must be a repository-relative file path.' -ForegroundColor Yellow
                        continue
                    }
                    $fullCertificatePath = Join-Path $RepositoryRoot $normalizedCertificatePath
                    if (-not (Test-Path -LiteralPath $fullCertificatePath -PathType Leaf)) {
                        Write-Host "The signing certificate '$normalizedCertificatePath' does not exist in the repository." -ForegroundColor Yellow
                        continue
                    }
                    if ([System.IO.Path]::GetExtension($fullCertificatePath) -in @('.pfx', '.p12')) {
                        Write-Host 'Use a public certificate (.cer, .crt or .der), not a private-key container.' -ForegroundColor Yellow
                        continue
                    }
                    $certificatePath = $normalizedCertificatePath
                }
                if (-not [string]::IsNullOrWhiteSpace($componentType) -and [string]::IsNullOrWhiteSpace($componentName)) {
                    Write-Host 'Enter the package unique name or assembly name for the bound component.' -ForegroundColor Yellow
                    continue
                }

                $entry = @{}
                foreach ($key in $Identity.Keys) {
                    if ([string]$key -notin $knownIdentityKeys) {
                        $entry[$key] = $Identity[$key]
                    }
                }
                $entry['name'] = $name.Trim()
                $entry['applicationId'] = $applicationId.Trim()
                if ($tenantId.Trim() -ne '$(AZURE_TENANT_ID)') {
                    $entry['tenantId'] = $tenantId.Trim()
                }
                if (-not [string]::IsNullOrWhiteSpace($certificatePath)) {
                    $entry['certificatePath'] = $certificatePath
                }
                if ($certificateType -ne 'TrustedIssuer') {
                    $entry['certificateType'] = $certificateType
                }
                if ($null -ne $version) {
                    $entry['version'] = [int]$version
                }
                if (-not [string]::IsNullOrWhiteSpace($componentType)) {
                    $componentEntry = @{}
                    if ($component -is [System.Collections.IDictionary]) {
                        foreach ($key in $component.Keys) {
                            if ([string]$key -notin $knownComponentKeys) {
                                $componentEntry[$key] = $component[$key]
                            }
                        }
                    }
                    $componentEntry['type'] = $componentType
                    $componentEntry['name'] = $componentName.Trim()
                    $entry['component'] = $componentEntry
                }
                if ($checkMode -ne 'warn') {
                    $entry['federatedCredentialCheck'] = $checkMode
                }
                return $entry
            }
            'Remove' { return $null }
            'Name' {
                $value = Read-TextWithDefault -Prompt "Managed identity record name for '$SolutionName'" -DefaultValue $name -PromptGuidanceLines @(
                    'This must match the primary name of the managedidentity record in the solution.'
                ) -PromptGuidanceDocRelativePath $HelpDocRelativePath -PromptGuidanceRef $HelpRef
                if (-not [string]::IsNullOrWhiteSpace($value)) { $name = $value.Trim() }
            }
            'ApplicationId' {
                $suggestedVariable = if ([string]::IsNullOrWhiteSpace($name)) {
                    'CONTOSO_MANAGED_IDENTITY_APP_ID'
                }
                else {
                    (($name -replace '[^A-Za-z0-9]', '_').ToUpperInvariant()) + '_APP_ID'
                }
                $defaultApplicationId = if ([string]::IsNullOrWhiteSpace($applicationId)) { "`$($suggestedVariable)" } else { $applicationId }
                $value = Read-TextWithDefault -Prompt "Application (client) ID for '$SolutionName'" -DefaultValue $defaultApplicationId -PromptGuidanceLines @(
                    'Use $(VARIABLE_NAME) and set that variable in each target environment, or enter the literal GUID for a shared identity.'
                ) -PromptGuidanceDocRelativePath $HelpDocRelativePath -PromptGuidanceRef $HelpRef
                $applicationId = $value.Trim()
            }
            'TenantId' {
                $value = Read-TextWithDefault -Prompt "Tenant ID for '$SolutionName'" -DefaultValue $tenantId -PromptGuidanceLines @(
                    '$(AZURE_TENANT_ID) is available in generated deployment jobs. Override it only for a different tenant.'
                ) -PromptGuidanceDocRelativePath $HelpDocRelativePath -PromptGuidanceRef $HelpRef
                $tenantId = $value.Trim()
            }
            'CertificatePath' {
                $value = Read-TextWithDefault -Prompt "Public signing certificate path for '$SolutionName'" -DefaultValue $certificatePath -AllowEmpty -PromptGuidanceLines @(
                    'Leave empty to skip FIC value reporting. Commit only the public certificate, never the .pfx.'
                ) -PromptGuidanceDocRelativePath $HelpDocRelativePath -PromptGuidanceRef $HelpRef
                $certificatePath = $value.Trim()
            }
            'CertificateType' {
                $typeSelection = Select-FromMenu -Title "Certificate type for '$SolutionName'" -Items @(
                    'Trusted issuer certificate (recommended for production)'
                    'Self-signed certificate (development only)'
                ) -PromptGuidanceLines @(
                    'Trusted issuer certificates hash the exact issuer and subject distinguished names.'
                    'Self-signed certificates use the SHA-256 hash of the public certificate.'
                ) -PromptGuidanceDocRelativePath $HelpDocRelativePath -PromptGuidanceRef $HelpRef
                if ($null -ne $typeSelection) {
                    $certificateType = @('TrustedIssuer', 'SelfSigned')[$typeSelection]
                }
            }
            'Version' {
                $versionSelection = Select-FromMenu -Title "Managed identity version for '$SolutionName'" -Items @(
                    'Keep the value exported in the solution'
                    'Version 2 (recommended)'
                    'Version 1 (legacy)'
                    'Version 0 (deprecated)'
                ) -PromptGuidanceLines @(
                    'Changing the version also changes the expected federated identity credential subject.'
                ) -PromptGuidanceDocRelativePath $HelpDocRelativePath -PromptGuidanceRef $HelpRef
                if ($null -ne $versionSelection) {
                    $version = @($null, 2, 1, 0)[$versionSelection]
                }
            }
            'Component' {
                $componentSelection = Select-FromMenu -Title "Bound component for '$SolutionName'" -Items @(
                    'Discover any bound plug-in package or assembly'
                    'Plug-in package'
                    'Plug-in assembly'
                ) -PromptGuidanceLines @(
                    'The component must be bound to the managed identity in the exported solution.'
                    'Use the package unique name for packages, or the assembly simple name for assemblies.'
                ) -PromptGuidanceDocRelativePath $HelpDocRelativePath -PromptGuidanceRef $HelpRef
                if ($null -ne $componentSelection) {
                    $componentType = @('', 'PluginPackage', 'PluginAssembly')[$componentSelection]
                    if ([string]::IsNullOrWhiteSpace($componentType)) {
                        $componentName = ''
                    }
                    else {
                        $value = Read-TextWithDefault -Prompt "Component name for '$SolutionName'" -DefaultValue $componentName -PromptGuidanceLines @(
                            'For a package, use uniquename from the pluginpackage component. For an assembly, use the assembly simple name.'
                        ) -PromptGuidanceDocRelativePath $HelpDocRelativePath -PromptGuidanceRef $HelpRef
                        $componentName = $value.Trim()
                    }
                }
            }
            'CheckMode' {
                $checkSelection = Select-FromMenu -Title "Federated credential check for '$SolutionName'" -Items @(
                    'warn: report values and warn when verification is unavailable (recommended)'
                    'error: fail the deployment when the credential cannot be verified'
                    'off: do not compute or verify the credential'
                ) -PromptGuidanceLines @(
                    'Verification uses the preview PAC managed-identity command and may be unavailable on Linux or for user-assigned managed identities.'
                ) -PromptGuidanceDocRelativePath $HelpDocRelativePath -PromptGuidanceRef $HelpRef
                if ($null -ne $checkSelection) {
                    $checkMode = @('warn', 'error', 'off')[$checkSelection]
                }
            }
        }
    }
}

function Invoke-SetupManagedIdentitySettingsEditor {
    <#
    .SYNOPSIS
        Edits the managedIdentities list for one solution.
    .DESCRIPTION
        Lists configured entries, edits or removes one entry, adds an entry, asserts
        that the solution has no managed identities, or disables validation for the
        solution. Changes stay in the supplied settings map until setup applies them.
    .PARAMETER Solution
        Selected solution record or editable entry.
    .PARAMETER SolutionSettings
        Editable solution configuration map keyed by solution name.
    .PARAMETER RepositoryRoot
        Repository root used to validate certificate paths.
    #>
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
    $entry = $null
    foreach ($key in @($SolutionSettings.Keys)) {
        if ([string]$key -ieq $solutionName) {
            $entry = $SolutionSettings[$key]
            break
        }
    }
    if ($null -eq $entry) {
        $entry = @{ name = $solutionName; deployUnmanaged = $false }
        $SolutionSettings[$solutionName] = $entry
    }
    if ($entry -isnot [System.Collections.IDictionary]) {
        throw "Solution settings for '$solutionName' must be an editable PowerShell data hashtable."
    }

    while ($true) {
        $identities = @((Get-OptionalObjectPropertyValue -InputObject $entry -PropertyName 'managedIdentities') |
                Where-Object { $null -ne $_ -and $_ -is [System.Collections.IDictionary] })
        $diagnostics = @(Get-SetupManagedIdentityDiagnostics -SolutionName $solutionName -SolutionEntry $entry -RepositoryRoot $RepositoryRoot)
        $warningCount = @($diagnostics | Where-Object { $_.Severity -eq 'Warning' }).Count
        $menuTitle = "Managed identities for '$solutionName'"
        if ($warningCount -gt 0) {
            $menuTitle += " ($warningCount warning(s))"
        }

        $menuItems = [System.Collections.Generic.List[string]]::new()
        $menuActions = [System.Collections.Generic.List[object]]::new()
        $menuSections = [System.Collections.Generic.List[object]]::new()
        $identityRows = [System.Collections.Generic.List[object]]::new()

        $menuItems.Add('Add a managed identity'); $menuActions.Add([pscustomobject]@{ Kind = 'Add' })
        $menuSections.Add([pscustomobject]@{ Title = 'Add'; StartIndex = 0; ItemCount = 1; IsAction = $true })

        $identityStartIndex = $menuItems.Count
        for ($identityIndex = 0; $identityIndex -lt $identities.Count; $identityIndex++) {
            $identity = $identities[$identityIndex]
            $identityName = [string](Get-OptionalObjectPropertyValue -InputObject $identity -PropertyName 'name')
            if ([string]::IsNullOrWhiteSpace($identityName)) { $identityName = 'unnamed' }
            $applicationId = [string](Get-OptionalObjectPropertyValue -InputObject $identity -PropertyName 'applicationId')
            if ([string]::IsNullOrWhiteSpace($applicationId)) { $applicationId = '(not set)' }
            $component = Get-OptionalObjectPropertyValue -InputObject $identity -PropertyName 'component'
            $componentType = [string](Get-OptionalObjectPropertyValue -InputObject $component -PropertyName 'type')
            $componentName = [string](Get-OptionalObjectPropertyValue -InputObject $component -PropertyName 'name')
            $componentText = if ([string]::IsNullOrWhiteSpace($componentType)) {
                'discover bound component'
            }
            elseif ([string]::IsNullOrWhiteSpace($componentName)) {
                $componentType
            }
            else {
                "$componentType '$componentName'"
            }
            $versionValue = Get-OptionalObjectPropertyValue -InputObject $identity -PropertyName 'version'
            $versionText = if ($null -eq $versionValue) { 'keep' } else { [string]$versionValue }
            $checkMode = [string](Get-OptionalObjectPropertyValue -InputObject $identity -PropertyName 'federatedCredentialCheck')
            if ([string]::IsNullOrWhiteSpace($checkMode)) { $checkMode = 'warn' }
            $identityWarningCount = @($diagnostics | Where-Object {
                    $_.Severity -eq 'Warning' -and [string]$_.IdentityName -eq $identityName
                }).Count

            $menuItems.Add("$identityName - $componentText")
            $menuActions.Add([pscustomobject]@{ Kind = 'Edit'; Identity = $identity })
            $identityRows.Add([pscustomobject]@{
                    Cells   = @($identityName, $applicationId, $componentText, $versionText, $checkMode, [string]$identityWarningCount)
                    Actions = @([pscustomobject]@{ Name = 'Remove' })
                })
        }
        if ($identityRows.Count -gt 0) {
            $menuSections.Add([pscustomobject]@{
                    Title      = 'Configured identities'
                    StartIndex = $identityStartIndex
                    ItemCount  = $identityRows.Count
                    Columns    = @('Identity', 'Application ID', 'Component', 'Version', 'FIC check', 'Warnings')
                    Rows       = $identityRows.ToArray()
                })
        }

        $moreOptionsStartIndex = $menuItems.Count
        $menuItems.Add('Assert this solution has no managed identities'); $menuActions.Add([pscustomobject]@{ Kind = 'AssertNone' })
        if ($entry.Contains('managedIdentities') -and $null -ne $entry['managedIdentities']) {
            $menuItems.Add('Disable managed identity validation'); $menuActions.Add([pscustomobject]@{ Kind = 'Disable' })
        }
        $menuItems.Add('Review required environment values and warnings'); $menuActions.Add([pscustomobject]@{ Kind = 'Review' })
        $menuItems.Add('Done'); $menuActions.Add([pscustomobject]@{ Kind = 'Done' })
        $menuSections.Add([pscustomobject]@{
                Title      = 'More options'
                StartIndex = $moreOptionsStartIndex
                ItemCount  = $menuItems.Count - $moreOptionsStartIndex
                IsAction   = $true
            })

        $selection = Select-FromMenu `
            -Title $menuTitle `
            -Items $menuItems.ToArray() `
            -MenuSections $menuSections.ToArray() `
            -PromptGuidanceLines @(
                'Select an identity to edit it, or use the row action to remove it.'
                'Every managedidentity component in the solution must have one entry when validation is enabled.'
                'Assert none writes an empty array and fails deployment if the solution unexpectedly contains a managed identity.'
            ) `
            -PromptGuidanceDocRelativePath $HelpDocRelativePath `
            -PromptGuidanceRef $HelpRef
        if ($null -eq $selection) {
            return
        }

        $rowAction = Get-SetupMenuRowAction -Selection $selection
        if ($null -ne $rowAction) {
            # A row-action index addresses the whole menu, where item 0 is the Add
            # action, so resolve the identity from the matching menu action.
            $removedIdentity = Get-OptionalObjectPropertyValue -InputObject $menuActions[$rowAction.Index] -PropertyName 'Identity'
            if ($null -eq $removedIdentity) {
                throw 'A managed identity table action did not target a configured identity.'
            }
            $removedName = [string](Get-OptionalObjectPropertyValue -InputObject $removedIdentity -PropertyName 'name')
            if ([string]::IsNullOrWhiteSpace($removedName)) { $removedName = 'unnamed' }
            if ($rowAction.Action -eq 'Remove' -and (Read-YesNo -Prompt "Remove managed identity '$removedName'?" -DefaultNo)) {
                $entry['managedIdentities'] = @($identities | Where-Object { $_ -ne $removedIdentity })
            }
            continue
        }

        $action = $menuActions[$selection]
        switch ($action.Kind) {
            'Review' {
                Show-SetupManagedIdentityDiagnostics -SolutionName $solutionName -Diagnostics $diagnostics
            }
            'Edit' {
                $updated = Read-SetupManagedIdentityEntry -Identity $action.Identity -RepositoryRoot $RepositoryRoot -SolutionName $solutionName -HelpDocRelativePath $HelpDocRelativePath -HelpRef $HelpRef
                if ($null -eq $updated) {
                    $entry['managedIdentities'] = @($identities | Where-Object { $_ -ne $action.Identity })
                }
                else {
                    $entry['managedIdentities'] = @($identities | ForEach-Object {
                            if ($_ -eq $action.Identity) { $updated } else { $_ }
                        })
                }
            }
            'Add' {
                $name = Read-TextWithDefault -Prompt "Managed identity record name for '$solutionName'" -DefaultValue '' -PromptGuidanceLines @(
                    'Use the primary name of the managedidentity record that is already in the solution.'
                ) -PromptGuidanceDocRelativePath $HelpDocRelativePath -PromptGuidanceRef $HelpRef
                if ([string]::IsNullOrWhiteSpace($name)) { continue }
                $suggestedVariable = (($name -replace '[^A-Za-z0-9]', '_').ToUpperInvariant()) + '_APP_ID'
                $newIdentity = @{
                    name          = $name.Trim()
                    applicationId = "`$($suggestedVariable)"
                }
                $updated = Read-SetupManagedIdentityEntry -Identity $newIdentity -RepositoryRoot $RepositoryRoot -SolutionName $solutionName -HelpDocRelativePath $HelpDocRelativePath -HelpRef $HelpRef
                if ($null -ne $updated) {
                    $entry['managedIdentities'] = @($identities + $updated)
                }
            }
            'AssertNone' { $entry['managedIdentities'] = @() }
            'Disable' { $entry['managedIdentities'] = $null }
            'Done' { return }
        }
    }
}

function Invoke-SetupSolutionAdvancedSettings {
    <#
    .SYNOPSIS
        Edits the supported advanced alm-config.psd1 settings for one solution.
    .DESCRIPTION
        Edits the deployUnmanaged flag, service-account configuration key, Code App
        paths and publish method, Power Pages Code Site paths, unmanaged cleanup
        mode, and the per-solution solutionCheck.enabled override.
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
        $managedIdentityWarningCount = @(
            Get-SetupManagedIdentityDiagnostics -SolutionName $solutionName -SolutionEntry $entry -RepositoryRoot $RepositoryRoot |
                Where-Object { $_.Severity -eq 'Warning' }
        ).Count

        $managedIdentitiesSupported = Test-SetupVersionCapabilitySupported -Capability 'managed-identities'
        $advancedSettingLabels = [System.Collections.Generic.List[string]]::new()
        $advancedMenuActions = [System.Collections.Generic.List[string]]::new()
        foreach ($field in @(
                @{ Label = 'Deploy unmanaged package'; Action = 'Deploy' }
                @{ Label = 'Service account config key'; Action = 'ServiceAccount' }
                @{ Label = 'Code app paths'; Action = 'CodeApps' }
                @{ Label = 'Code app publish method'; Action = 'Publish' }
                @{ Label = 'Code site paths'; Action = 'CodeSites' }
            )) {
            $advancedSettingLabels.Add([string]$field.Label)
            $advancedMenuActions.Add([string]$field.Action)
        }
        if ($managedIdentitiesSupported) {
            $advancedSettingLabels.Add('Managed identities')
            $advancedMenuActions.Add('ManagedIdentities')
        }
        $advancedSettingLabels.Add('Solution check override')
        $advancedMenuActions.Add('Check')
        if (Test-SetupVersionCapabilitySupported -Capability 'unmanaged-cleanup') {
            $advancedSettingLabels.Add('Unmanaged cleanup')
            $advancedMenuActions.Add('UnmanagedCleanup')
        }
        $advancedMenuActions.Add('Done')
        $advancedSettingItems = @(Get-SetupSolutionAdvancedSettingsMenuItems -Entry $entry -ManagedIdentityWarningCount $managedIdentityWarningCount)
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
            'UnmanagedCleanup' {
                $currentCleanup = [string](Get-OptionalObjectPropertyValue -InputObject $entry -PropertyName 'unmanagedCleanup')
                if ([string]::IsNullOrWhiteSpace($currentCleanup)) { $currentCleanup = 'Remove' }
                $cleanupSelection = Select-FromMenu `
                    -Title "Unmanaged cleanup mode for '$solutionLabel' (current: $currentCleanup)" `
                    -Items @(
                        'Remove stale components from the solution only'
                        'Delete stale components that are safe to delete'
                    ) `
                    -PromptGuidanceLines @(
                        'Remove is the default: obsolete unmanaged component memberships are unlinked, but the records or metadata remain in the environment.'
                        'Delete also calls the resolved live delete operation for unshared, unblocked components. Components in another solution are only removed from this solution.'
                    ) `
                    -PromptGuidanceDocRelativePath $HelpDocRelativePath `
                    -PromptGuidanceRef $HelpRef
                if ($null -ne $cleanupSelection) {
                    if ($cleanupSelection -eq 1) {
                        $entry['unmanagedCleanup'] = 'Delete'
                    }
                    else {
                        $entry['unmanagedCleanup'] = $null
                    }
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
            'ManagedIdentities' {
                if (Test-SetupVersionCapabilitySupported -Capability 'managed-identities') {
                    Invoke-SetupManagedIdentitySettingsEditor `
                        -Solution $Solution `
                        -SolutionSettings $SolutionSettings `
                        -RepositoryRoot $RepositoryRoot `
                        -HelpDocRelativePath $HelpDocRelativePath `
                        -HelpRef $HelpRef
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
        serviceAccountUpnConfigKey, solutionCheck, managedIdentities and unmanagedCleanup) are written when present; a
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
            $ownedPropertyNames = @('mappings', 'codeApps', 'codeSites', 'codeAppPublishMethod', 'serviceAccountUpnConfigKey', 'solutionCheck', 'managedIdentities', 'unmanagedCleanup')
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
                        if ($propertyName -eq 'managedIdentities') {
                            # An empty array is meaningful for this key (assert none), but a
                            # function or if-expression return unrolls it to no output.
                            $ownedValue = $null
                            if ($solution -is [System.Collections.IDictionary] -and $solution.Contains($propertyName)) {
                                $rawValue = $solution[$propertyName]
                                if ($null -ne $rawValue) { $ownedValue = [object[]]@($rawValue) }
                            }
                        }
                        [void]$writtenOwnedProperties.Add($propertyName)
                        if ($propertyName -eq 'codeAppPublishMethod' -and $null -ne $ownedValue -and [string]$ownedValue -notin @('solution', 'pac')) {
                            throw "Solution '$solutionName' codeAppPublishMethod '$ownedValue' is invalid. Use 'solution' or 'pac'."
                        }
                        if ($propertyName -eq 'unmanagedCleanup' -and $null -ne $ownedValue -and [string]$ownedValue -notin @('Remove', 'Delete')) {
                            throw "Solution '$solutionName' unmanagedCleanup '$ownedValue' is invalid. Use 'Remove' or 'Delete'."
                        }
                        if ($null -eq $ownedValue) { continue }
                        if ($propertyName -in @('mappings', 'codeApps', 'codeSites')) {
                            $ownedValue = @($ownedValue)
                            if ($ownedValue.Count -eq 0) { continue }
                        }
                        if ($propertyName -eq 'managedIdentities') {
                            $ownedValue = @($ownedValue)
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
                if ($propertyName -eq 'managedIdentities') {
                    $ownedValue = $null
                    if ($solution -is [System.Collections.IDictionary] -and $solution.Contains($propertyName)) {
                        $rawValue = $solution[$propertyName]
                        if ($null -ne $rawValue) { $ownedValue = [object[]]@($rawValue) }
                    }
                }
                if ($propertyName -eq 'codeAppPublishMethod' -and $null -ne $ownedValue -and [string]$ownedValue -notin @('solution', 'pac')) {
                    throw "Solution '$solutionName' codeAppPublishMethod '$ownedValue' is invalid. Use 'solution' or 'pac'."
                }
                if ($propertyName -eq 'unmanagedCleanup' -and $null -ne $ownedValue -and [string]$ownedValue -notin @('Remove', 'Delete')) {
                    throw "Solution '$solutionName' unmanagedCleanup '$ownedValue' is invalid. Use 'Remove' or 'Delete'."
                }
                if ($null -eq $ownedValue) { continue }
                if ($propertyName -in @('mappings', 'codeApps', 'codeSites')) {
                    $ownedValue = @($ownedValue)
                    if ($ownedValue.Count -eq 0) { continue }
                }
                if ($propertyName -eq 'managedIdentities') {
                    $ownedValue = @($ownedValue)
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
