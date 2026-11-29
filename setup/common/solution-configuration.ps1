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
        Returns the effective per-solution solution-check override label.
    .DESCRIPTION
        A missing enabled key means the global/default setting applies. Other
        per-solution checker options do not change this label because only the
        enabled override is editable in guided setup.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter()][AllowNull()]$SolutionCheck)

    $hasEnabled = (
        ($SolutionCheck -is [System.Collections.IDictionary] -and $SolutionCheck.Contains('enabled')) -or
        ($null -ne $SolutionCheck -and $SolutionCheck.PSObject.Properties.Name -contains 'enabled')
    )
    if (-not $hasEnabled) {
        return 'default'
    }
    if ([bool](Get-OptionalObjectPropertyValue -InputObject $SolutionCheck -PropertyName 'enabled')) {
        return 'enabled'
    }
    return 'disabled'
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
        Each label carries the current value so the menu is self-describing without a
        separate settings table. The caller maps the returned positions to actions.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Returns menu item labels for the advanced solution settings collection.')]
    [CmdletBinding()]
    [OutputType([object[]])]
    param([Parameter()][AllowNull()]$Entry)

    $deployUnmanaged = [bool](Get-OptionalObjectPropertyValue -InputObject $Entry -PropertyName 'deployUnmanaged')
    $serviceAccountKey = [string](Get-OptionalObjectPropertyValue -InputObject $Entry -PropertyName 'serviceAccountUpnConfigKey')
    $codeApps = @((Get-OptionalObjectPropertyValue -InputObject $Entry -PropertyName 'codeApps') |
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

        # The browser has no Spectre renderer, so project the same summary as text.
        $browserSetup = $null -ne (Get-SetupWebHost)
        if ($selectedSolutions.Count -eq 0) {
            if ($browserSetup) {
                Write-Host 'No solutions selected yet.'
            }
            else {
                [Spectre.Console.AnsiConsole]::MarkupLine('[grey]No solutions selected yet.[/]')
            }
        }
        elseif ($browserSetup) {
            $solutionRows = @(
                for ($solutionIndex = 0; $solutionIndex -lt $selectedSolutions.Count; $solutionIndex++) {
                    $solution = $selectedSolutions[$solutionIndex]
                    $solutionName = Get-SetupSolutionIdentity -Solution $solution
                    , @(
                        [string]($solutionIndex + 1)
                        (Get-SetupSolutionLabel -Solution $solution)
                        (Get-SetupSolutionAdvancedSettingsSummaryForSolution -SolutionSettings $SolutionSettings -SolutionName $solutionName)
                    )
                }
            )
            Add-SetupWebContentBlock -Block ([ordered]@{
                    type    = 'table'
                    heading = 'Selected solutions (dependency order)'
                    columns = @('#', 'Solution', 'Advanced settings')
                    rows    = $solutionRows
                })
            Write-Host 'Selected solutions (dependency order)' -ForegroundColor Green
            for ($solutionIndex = 0; $solutionIndex -lt $selectedSolutions.Count; $solutionIndex++) {
                $solution = $selectedSolutions[$solutionIndex]
                $solutionName = Get-SetupSolutionIdentity -Solution $solution
                $summaryText = Get-SetupSolutionAdvancedSettingsSummaryForSolution -SolutionSettings $SolutionSettings -SolutionName $solutionName
                Write-Host ("  {0}. {1} - {2}" -f ($solutionIndex + 1), (Get-SetupSolutionLabel -Solution $solution), $summaryText)
            }
        }
        else {
            [Spectre.Console.AnsiConsole]::MarkupLine('[bold green]Selected solutions (dependency order)[/]')
            $table = New-SpectreTable -Columns @('#', 'Solution', 'Advanced settings')
            for ($solutionIndex = 0; $solutionIndex -lt $selectedSolutions.Count; $solutionIndex++) {
                $solution = $selectedSolutions[$solutionIndex]
                $solutionName = Get-SetupSolutionIdentity -Solution $solution
                Add-SpectreTableRow -Table $table -Cells @(
                    [string]($solutionIndex + 1),
                    (Get-SetupSolutionLabel -Solution $solution),
                    (Get-SetupSolutionAdvancedSettingsSummaryForSolution -SolutionSettings $SolutionSettings -SolutionName $solutionName)
                )
            }

            [Spectre.Console.AnsiConsole]::Write($table)
        }

        if ($browserSetup) {
            Write-Host ''
        }
        else {
            [Spectre.Console.AnsiConsole]::WriteLine()
        }

        $menuItems = @('Add a solution')
        $menuItems += @($selectedSolutions | ForEach-Object { Get-SetupSolutionLabel -Solution $_ })
        if ($selectedSolutions.Count -gt 0) {
            $menuItems += 'Clear list'
        }
        $menuItems += 'Done'

        if ($pendingAction -eq 'Add') {
            $selection = 0
            $pendingAction = ''
        }
        else {
            $selection = Select-FromMenu `
                -Title 'Manage solutions' `
                -Items $menuItems `
                -ActionItems @('Done') `
                -ActionSectionTitle '---' `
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

        $selectedSolutionIndex = $selection - 1
        if ($selectedSolutionIndex -ge 0 -and $selectedSolutionIndex -lt $selectedSolutions.Count) {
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

        switch ($menuItems[$selection]) {
            'Add a solution' {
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
            'Clear list' {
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

function Invoke-SetupSolutionAdvancedSettings {
    <#
    .SYNOPSIS
        Edits the supported advanced alm-config.psd1 settings for one solution.
    .DESCRIPTION
        Edits the deployUnmanaged flag, service-account configuration key, Code App
        paths and publish method, and the per-solution solutionCheck.enabled override.
        Other mappings and checker settings are preserved. Code App paths are validated
        against the repository before they are stored. Changes stay in the supplied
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
        $publishMethod = [string](Get-OptionalObjectPropertyValue -InputObject $entry -PropertyName 'codeAppPublishMethod')
        if ([string]::IsNullOrWhiteSpace($publishMethod)) {
            $publishMethod = 'solution'
        }
        $checkValue = Get-OptionalObjectPropertyValue -InputObject $entry -PropertyName 'solutionCheck'
        $checkText = Get-SetupSolutionCheckOverrideText -SolutionCheck $checkValue
        $checkSelectionLabels = @(
            'Use the global/default solution check setting'
            'Enable the solution check for this solution'
            'Disable the solution check for this solution'
        )

        # Current values belong on the menu items so each choice is self-describing.
        $advancedMenuItems = @(Get-SetupSolutionAdvancedSettingsMenuItems -Entry $entry) + @('Done')
        $advancedMenuActions = @('Deploy', 'ServiceAccount', 'CodeApps', 'Publish', 'Check', 'Done')
        $selection = Select-FromMenu `
            -Title "Advanced settings for '$solutionLabel'" `
            -Items $advancedMenuItems `
            -ActionItems @('Done') `
            -ActionSectionTitle '---' `
            -PromptGuidanceLines @(
                'Each value is written to alm-config.psd1 when setup applies the repository change.'
                'Mappings, other checker options and unrelated solution properties are preserved.'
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
                $checkSelection = Select-FromMenu `
                    -Title "Solution check override for '$solutionLabel' (current: $checkText)" `
                    -Items $checkSelectionLabels `
                    -PromptGuidanceLines @(
                        'Only the per-solution enabled override is edited; other checker settings are preserved.'
                    ) `
                    -PromptGuidanceDocRelativePath $HelpDocRelativePath `
                    -PromptGuidanceRef $HelpRef
                if ($null -ne $checkSelection) {
                    if ($checkSelection -eq 0) {
                        # Returning to the global/default behavior removes only the
                        # enabled override so any other checker settings survive.
                        if ($checkValue -is [System.Collections.IDictionary] -and $checkValue.Contains('enabled')) {
                            $null = $checkValue.Remove('enabled')
                        }
                        if ($checkValue -is [System.Collections.IDictionary] -and $checkValue.Count -gt 0) {
                            $entry['solutionCheck'] = $checkValue
                        }
                        else {
                            $entry['solutionCheck'] = $null
                        }
                    }
                    else {
                        if ($checkValue -isnot [System.Collections.IDictionary]) {
                            $checkValue = @{}
                        }
                        $checkValue['enabled'] = ($checkSelection -eq 1)
                        $entry['solutionCheck'] = $checkValue
                    }
                }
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
        editable advanced fields (mappings, codeApps, codeAppPublishMethod,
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
        the solutions value, preserving unrelated source. Parse/root/import errors throw.
        Returns whether the resulting text differs from the text read after creation,
        not whether a file was created. Writes are not transactional.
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
            $ownedPropertyNames = @('mappings', 'codeApps', 'codeAppPublishMethod', 'serviceAccountUpnConfigKey', 'solutionCheck')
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
                        if ($propertyName -in @('mappings', 'codeApps')) {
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
                if ($propertyName -in @('mappings', 'codeApps')) {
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
    [CmdletBinding()]
    [OutputType([System.Collections.IDictionary])]
    param()

    return [ordered]@{
        geo               = 'Europe'
        failThreshold     = 'Critical'
        ruleSet           = 'Solution Checker'
        excludedFiles     = @()
        ruleLevelOverride = @()
        maxParallel       = 4
        enabled           = $false
    }
}

function ConvertTo-SolutionCheckerSettings {
    [CmdletBinding()]
    [OutputType([System.Collections.IDictionary])]
    param(
        [Parameter()][AllowNull()][object]$Settings,
        [Parameter()][switch]$UseDefaults
    )

    $result = [ordered]@{}
    if ($UseDefaults) {
        foreach ($key in (Get-SolutionCheckerDefaultSettings).Keys) {
            $result[$key] = Copy-SetupDataValue -Value (Get-SolutionCheckerDefaultSettings)[$key]
        }
    }
    if ($Settings -is [System.Collections.IDictionary]) {
        foreach ($key in (Get-SolutionCheckerDefaultSettings).Keys) {
            if ($Settings.Contains($key)) {
                $result[$key] = Copy-SetupDataValue -Value $Settings[$key]
            }
        }
    }
    return $result
}

function Test-SolutionCheckerSettings {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][System.Collections.IDictionary]$Settings,
        [Parameter()][switch]$AllowPartial
    )

    $defaults = Get-SolutionCheckerDefaultSettings
    if (-not $AllowPartial) {
        foreach ($key in $defaults.Keys) {
            if (-not $Settings.Contains($key)) { throw "Solution Checker setting '$key' is required." }
        }
    }
    if ($Settings.Contains('enabled') -and $Settings.enabled -isnot [bool]) {
        throw "Solution Checker setting 'enabled' must be a Boolean."
    }
    if ($Settings.Contains('geo') -and ($Settings.geo -isnot [string] -or [string]::IsNullOrWhiteSpace($Settings.geo))) {
        throw "Solution Checker setting 'geo' must be non-empty text."
    }
    if ($Settings.Contains('failThreshold') -and [string]$Settings.failThreshold -notin @('Critical', 'High', 'Medium', 'Low', 'Informational')) {
        throw "Solution Checker setting 'failThreshold' must be Critical, High, Medium, Low, or Informational."
    }
    if ($Settings.Contains('ruleSet') -and ($Settings.ruleSet -isnot [string] -or [string]::IsNullOrWhiteSpace($Settings.ruleSet))) {
        throw "Solution Checker setting 'ruleSet' must be non-empty text or 'none'."
    }
    if ($Settings.Contains('excludedFiles') -and $Settings.excludedFiles -isnot [array]) {
        throw "Solution Checker setting 'excludedFiles' must be an array of strings."
    }
    if ($Settings.Contains('excludedFiles') -and @($Settings.excludedFiles | Where-Object { $_ -isnot [string] }).Count -gt 0) {
        throw "Solution Checker setting 'excludedFiles' must contain only strings."
    }
    if ($Settings.Contains('ruleLevelOverride') -and $Settings.ruleLevelOverride -isnot [array]) {
        throw "Solution Checker setting 'ruleLevelOverride' must be an array."
    }
    if ($Settings.Contains('maxParallel')) {
        if ($Settings.maxParallel -isnot [int] -or [int]$Settings.maxParallel -lt 1 -or [int]$Settings.maxParallel -gt 8) {
            throw "Solution Checker setting 'maxParallel' must be an integer from 1 through 8."
        }
    }
    return $true
}

function Get-SolutionCheckerConfiguration {
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param([Parameter()][AllowNull()][System.Collections.IDictionary]$Configuration)

    $global = ConvertTo-SolutionCheckerSettings -Settings $(if ($Configuration -and $Configuration.Contains('solutionCheck')) { $Configuration.solutionCheck } else { $null }) -UseDefaults
    $solutions = [ordered]@{}
    foreach ($solution in @($(if ($Configuration -and $Configuration.Contains('solutions')) { $Configuration.solutions } else { @() }))) {
        if ($solution -isnot [System.Collections.IDictionary] -or [string]::IsNullOrWhiteSpace([string]$solution.name)) { continue }
        $checker = if ($solution.Contains('solutionCheck')) {
            ConvertTo-SolutionCheckerSettings -Settings $solution.solutionCheck
        }
        else { $null }
        $solutions[[string]$solution.name] = $checker
    }
    return [pscustomobject]@{ Global = $global; Solutions = $solutions }
}

function Get-SolutionCheckerEffectiveSettings {
    [CmdletBinding()]
    [OutputType([System.Collections.IDictionary])]
    param(
        [Parameter(Mandatory)][System.Collections.IDictionary]$Global,
        [Parameter()][AllowNull()][System.Collections.IDictionary]$Override
    )

    $effective = ConvertTo-SolutionCheckerSettings -Settings $Global -UseDefaults
    if ($Override) {
        foreach ($key in @($effective.Keys)) {
            if ($Override.Contains($key)) { $effective[$key] = Copy-SetupDataValue -Value $Override[$key] }
        }
    }
    [void](Test-SolutionCheckerSettings -Settings $effective)
    return $effective
}

function Get-SolutionCheckerConfigurationSummary {
    param([Parameter(Mandatory)][pscustomobject]$Configuration)
    $enabled = if ($Configuration.Global.enabled) { 'enabled' } else { 'disabled' }
    $count = @($Configuration.Solutions.Keys).Count
    return "Solution Checker $enabled; $count per-solution override(s); geo=$($Configuration.Global.geo), threshold=$($Configuration.Global.failThreshold), maxParallel=$($Configuration.Global.maxParallel)"
}

function Show-SolutionCheckerConfiguration {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][pscustomobject]$Configuration,
        [Parameter()][string]$Heading = 'Current Solution Checker configuration'
    )

    $rows = [System.Collections.Generic.List[object]]::new()
    foreach ($key in @('enabled', 'geo', 'failThreshold', 'ruleSet', 'excludedFiles', 'ruleLevelOverride', 'maxParallel')) {
        $value = $Configuration.Global[$key]
        $display = if ($value -is [array]) { ConvertTo-SolutionCheckerLiteral -Value $value } else { [string]$value }
        $rows.Add(@('Global', $key, $display))
    }
    foreach ($name in $Configuration.Solutions.Keys) {
        $override = $Configuration.Solutions[$name]
        $effective = Get-SolutionCheckerEffectiveSettings -Global $Configuration.Global -Override $override
        $state = if ($null -eq $override) { 'inherits global' } else { 'override' }
        $rows.Add(@([string]$name, 'state', $state))
        $rows.Add(@([string]$name, 'effective', "enabled=$($effective.enabled); geo=$($effective.geo); threshold=$($effective.failThreshold); ruleSet=$($effective.ruleSet); maxParallel=$($effective.maxParallel)"))
    }

    if ($null -ne (Get-SetupWebHost)) {
        Add-SetupWebContentBlock -Block ([ordered]@{
                type    = 'table'
                heading = $Heading
                columns = @('Scope', 'Setting', 'Value')
                rows    = @($rows)
            })
        Write-Host $Heading -ForegroundColor Green
        foreach ($row in $rows) { Write-Host ("  {0} | {1} | {2}" -f $row[0], $row[1], $row[2]) }
        return
    }

    Write-Host $Heading -ForegroundColor Green
    $table = New-SpectreTable -Columns @('Scope', 'Setting', 'Value')
    foreach ($row in $rows) { Add-SpectreTableRow -Table $table -Cells $row }
    [Spectre.Console.AnsiConsole]::Write($table)
}

function Invoke-SolutionCheckerConfigurationEditor {
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param([Parameter(Mandatory)][pscustomobject]$InitialConfiguration)

    $configuration = [pscustomobject]@{
        Global   = ConvertTo-SolutionCheckerSettings -Settings $InitialConfiguration.Global -UseDefaults
        Solutions = [ordered]@{}
    }
    foreach ($name in $InitialConfiguration.Solutions.Keys) {
        $configuration.Solutions[$name] = if ($null -eq $InitialConfiguration.Solutions[$name]) { $null } else {
            ConvertTo-SolutionCheckerSettings -Settings $InitialConfiguration.Solutions[$name]
        }
    }
    $editSettings = {
        param([System.Collections.IDictionary]$settings, [bool]$partial)
        foreach ($key in @('enabled', 'geo', 'failThreshold', 'ruleSet', 'excludedFiles', 'ruleLevelOverride', 'maxParallel')) {
            if ($partial -and $key -eq 'maxParallel') { continue }
            if ($partial -and -not $settings.Contains($key)) { continue }
            $current = if ($settings.Contains($key)) { $settings[$key] } else { (Get-SolutionCheckerDefaultSettings)[$key] }
            if ($key -eq 'enabled') {
                $choice = Select-FromMenu -Title 'Solution Checker enabled' -Items @('Enabled', 'Disabled')
                if ($null -ne $choice) { $settings[$key] = ($choice -eq 0) }
                continue
            }
            $display = if ($current -is [array]) { ConvertTo-SolutionCheckerLiteral -Value $current } else { [string]$current }
            $value = Read-TextWithDefault -Prompt $key -DefaultValue $display
            if ($key -in @('excludedFiles', 'ruleLevelOverride')) {
                $parsed = ConvertFrom-AlmConfigContentForSetup -ConfigContent "@{ value = $value }"
                $settings[$key] = @($parsed.value)
            }
            elseif ($key -eq 'maxParallel') { $settings[$key] = [int]$value }
            else { $settings[$key] = [string]$value }
        }
        [void](Test-SolutionCheckerSettings -Settings $settings -AllowPartial:$partial)
    }

    while ($true) {
        $solutionNames = @($configuration.Solutions.Keys)
        Write-Section -Message 'Configure Solution Checker' -GuidanceLines @(
            'Review the effective global and per-solution checker configuration before choosing an action.',
            'Per-solution settings inherit global values unless an override is saved.'
        ) -GuidanceDocRelativePath 'docs/config/alm-config.md'
        Show-SolutionCheckerConfiguration -Configuration $configuration
        Write-Host ''
        $items = @('Edit global settings', 'Reset global settings')
        if ($solutionNames.Count -gt 0) { $items += 'Edit per-solution settings' }
        $items += 'Done'
        $selection = Select-FromMenu -Title 'Configure Solution Checker' -Items $items -ActionItems @('Done') -ActionSectionTitle '---'
        if ($null -eq $selection -or $items[$selection] -eq 'Done') { return $configuration }
        switch ($items[$selection]) {
            'Edit global settings' { & $editSettings $configuration.Global $false }
            'Reset global settings' { $configuration.Global = Get-SolutionCheckerDefaultSettings }
            'Edit per-solution settings' {
                Show-SolutionCheckerConfiguration -Configuration $configuration -Heading 'Select a solution to configure'
                $index = Select-FromMenu -Title 'Select a solution' -Items $solutionNames
                if ($null -eq $index) { continue }
                $name = $solutionNames[$index]
                $override = if ($configuration.Solutions[$name]) { $configuration.Solutions[$name] } else { [ordered]@{} }
                $subItems = @('Edit override', 'Inherit global settings')
                Show-SolutionCheckerConfiguration -Configuration $configuration -Heading "Current settings for '$name'"
                $subSelection = Select-FromMenu -Title "Solution Checker settings for '$name'" -Items $subItems
                if ($subSelection -eq 0) { & $editSettings $override $true; $configuration.Solutions[$name] = $override }
                elseif ($subSelection -eq 1) { $configuration.Solutions[$name] = $null }
            }
        }
    }
}

function ConvertTo-SolutionCheckerLiteral {
    param([AllowNull()]$Value, [int]$Indent = 0)
    $prefix = (' ' * $Indent)
    if ($null -eq $Value) { return '$null' }
    if ($Value -is [bool]) { return $(if ($Value) { '$true' } else { '$false' }) }
    if ($Value -is [string]) { return "'" + $Value.Replace("'", "''") + "'" }
    if ($Value -is [System.Collections.IDictionary]) {
        $lines = @('@{')
        foreach ($key in $Value.Keys) {
            $lines += (' ' * ($Indent + 4)) + "$key = " + (ConvertTo-SolutionCheckerLiteral -Value $Value[$key] -Indent ($Indent + 4))
        }
        $lines += $prefix + '}'
        return ($lines -join "`n")
    }
    if ($Value -is [array]) {
        if ($Value.Count -eq 0) { return '@()' }
        $lines = @('@(')
        foreach ($item in $Value) { $lines += (' ' * ($Indent + 4)) + (ConvertTo-SolutionCheckerLiteral -Value $item -Indent ($Indent + 4)) }
        $lines += $prefix + ')'
        return ($lines -join "`n")
    }
    return ([string]$Value)
}

function Set-AlmConfigSolutionCheckerInFile {
    [CmdletBinding(SupportsShouldProcess = $true)]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory)][string]$ConfigPath,
        [Parameter(Mandatory)][pscustomobject]$CheckerConfiguration,
        [Parameter()][switch]$CreateIfMissing,
        [Parameter()][string]$TemplatePath
    )

    if (-not $PSCmdlet.ShouldProcess($ConfigPath, 'Update Solution Checker configuration')) { return $false }
    if (-not (Test-Path -LiteralPath $ConfigPath)) {
        if (-not $CreateIfMissing) { throw "alm-config.psd1 not found: $ConfigPath" }
        if ($TemplatePath -and (Test-Path -LiteralPath $TemplatePath)) { Copy-Item $TemplatePath $ConfigPath -Force }
        else { Set-Content -LiteralPath $ConfigPath -Value "@{`n}`n" -NoNewline }
    }
    $content = Get-Content -LiteralPath $ConfigPath -Raw
    $config = Get-AlmConfigForSetup -ConfigPath $ConfigPath
    $global = ConvertTo-SolutionCheckerSettings -Settings $CheckerConfiguration.Global -UseDefaults
    [void](Test-SolutionCheckerSettings -Settings $global)
    $tokens = $null; $errors = $null
    $ast = [System.Management.Automation.Language.Parser]::ParseInput($content, [ref]$tokens, [ref]$errors)
    if ($errors.Count -gt 0) { throw "Could not parse existing alm-config.psd1 '$ConfigPath': $($errors[0].Message)" }
    $root = $ast.Find({ param($node) $node -is [System.Management.Automation.Language.HashtableAst] }, $false)
    if (-not $root) { throw "Could not find the root hashtable in '$ConfigPath'." }
    $replacements = [System.Collections.Generic.List[object]]::new()
    $setBlock = {
        param($hashtable, $propertyName, $value)
        $entry = $hashtable.KeyValuePairs | Where-Object { [string]$_.Item1.SafeGetValue() -ieq $propertyName } | Select-Object -First 1
        $literal = ConvertTo-SolutionCheckerLiteral -Value $value -Indent 8
        if ($entry) { $replacements.Add([pscustomobject]@{ Start = $entry.Item2.Extent.StartOffset; End = $entry.Item2.Extent.EndOffset; Text = $literal }) }
        else {
            $insert = "`n        $propertyName = $literal"
            $replacements.Add([pscustomobject]@{ Start = $hashtable.Extent.EndOffset - 1; End = $hashtable.Extent.EndOffset - 1; Text = $insert })
        }
    }
    $globalEntry = $root.KeyValuePairs | Where-Object { [string]$_.Item1.SafeGetValue() -ieq 'solutionCheck' } | Select-Object -First 1
    if ($globalEntry) {
        $globalAst = $globalEntry.Item2.Find({ param($node) $node -is [System.Management.Automation.Language.HashtableAst] }, $false)
        if ($globalAst) {
            foreach ($key in (Get-SolutionCheckerDefaultSettings).Keys) { & $setBlock $globalAst $key $global[$key] }
        }
        else {
            $replacements.Add([pscustomobject]@{ Start = $globalEntry.Item2.Extent.StartOffset; End = $globalEntry.Item2.Extent.EndOffset; Text = ConvertTo-SolutionCheckerLiteral -Value $global -Indent 4 })
        }
    }
    else {
        $replacements.Add([pscustomobject]@{ Start = $root.Extent.EndOffset - 1; End = $root.Extent.EndOffset - 1; Text = "`n    solutionCheck = " + (ConvertTo-SolutionCheckerLiteral -Value $global -Indent 4) + "`n" })
    }
    $solutionEntry = $root.KeyValuePairs | Where-Object { [string]$_.Item1.SafeGetValue() -ieq 'solutions' } | Select-Object -First 1
    if ($solutionEntry -and $CheckerConfiguration.Solutions) {
        $solutionArray = $solutionEntry.Item2.Find({ param($node) $node -is [System.Management.Automation.Language.ArrayExpressionAst] }, $true)
        foreach ($solutionAst in @($solutionArray.FindAll({ param($node) $node -is [System.Management.Automation.Language.HashtableAst] }, $true))) {
            $nameEntry = $solutionAst.KeyValuePairs | Where-Object { [string]$_.Item1.SafeGetValue() -ieq 'name' } | Select-Object -First 1
            $name = if ($nameEntry) { [string]$nameEntry.Item2.SafeGetValue() } else { '' }
            if (-not $CheckerConfiguration.Solutions.Contains($name)) { continue }
            $override = $CheckerConfiguration.Solutions[$name]
            $checkerEntry = $solutionAst.KeyValuePairs | Where-Object { [string]$_.Item1.SafeGetValue() -ieq 'solutionCheck' } | Select-Object -First 1
            if (-not $checkerEntry) {
                $replacements.Add([pscustomobject]@{ Start = $solutionAst.Extent.EndOffset - 1; End = $solutionAst.Extent.EndOffset - 1; Text = "`n            solutionCheck = @{}" })
            }
            else {
                $checkerAst = $checkerEntry.Item2.Find({ param($node) $node -is [System.Management.Automation.Language.HashtableAst] }, $false)
                if (-not $checkerAst) {
                    $replacementValue = if ($override) { $override } else { @{} }
                    $replacements.Add([pscustomobject]@{ Start = $checkerEntry.Item2.Extent.StartOffset; End = $checkerEntry.Item2.Extent.EndOffset; Text = ConvertTo-SolutionCheckerLiteral -Value $replacementValue -Indent 12 })
                }
                else {
                    foreach ($key in (Get-SolutionCheckerDefaultSettings).Keys) {
                        if ($null -ne $override -and $override.Contains($key)) { & $setBlock $checkerAst $key $override[$key] }
                    }
                }
            }
        }
    }
    foreach ($replacement in @($replacements | Sort-Object Start -Descending)) {
        $content = $content.Substring(0, $replacement.Start) + $replacement.Text + $content.Substring($replacement.End)
    }
    if ($content -ne (Get-Content -LiteralPath $ConfigPath -Raw)) { Set-Content -LiteralPath $ConfigPath -Value $content -NoNewline; return $true }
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
        foreach ($entry in $Value.GetEnumerator()) {
            $escapedKey = ([string]$entry.Key).Replace("'", "''")
            $serializedValue = ConvertTo-SetupPowerShellDataLiteral -Value $entry.Value -Indent $childIndent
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
