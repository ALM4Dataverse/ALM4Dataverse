function Read-SecretText {
    <#
    .SYNOPSIS
        Reads masked input and returns its plaintext string.
    .DESCRIPTION
        Masking is display-only, not SecureString storage. Nonblank input retains
        whitespace. Blank input retries unless AllowEmpty, which returns an empty
        string even for whitespace-only input. Prompt failures propagate after
        status-bar cleanup. Escape returns to the current setup menu or cancels when
        no previous menu or step exists. A single guidance panel is always shown;
        prompts without specific guidance receive concise input help.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][string]$Prompt,
        [Parameter()][string[]]$PromptGuidanceLines,
        [Parameter()][string]$PromptGuidanceDocRelativePath,
        [Parameter()][string]$PromptGuidanceRef,
        [Parameter()][switch]$AllowEmpty
    )

    Initialize-SpectreConsole

    while ($true) {
        if ([string]::IsNullOrWhiteSpace($Prompt)) {
            throw 'Read-SecretText received an empty prompt label. This would create an ambiguous input prompt.'
        }

        Write-SetupPromptFrame `
            -PromptText $Prompt `
            -PromptKind 'Secret' `
            -PromptGuidanceLines $PromptGuidanceLines `
            -PromptGuidanceDocRelativePath $PromptGuidanceDocRelativePath `
            -PromptGuidanceRef $PromptGuidanceRef
        Show-SetupStatusBarAtBottom -PromptKind 'Secret'
        $textPrompt = [Spectre.Console.TextPrompt[string]]::new((Get-SetupPromptInlineText -PromptKind 'Secret' -PromptText $Prompt))
        $textPrompt.IsSecret = $true
        if ($AllowEmpty) {
            $textPrompt.AllowEmpty = $true
        }

        try {
            $value = Invoke-SetupPromptWithEscapeNavigation -ArgumentList @($textPrompt) -ScriptBlock {
                param($promptObject)
                $promptObject.Show([Spectre.Console.AnsiConsole]::Console)
            }
        }
        finally {
            Clear-SetupStatusBarAtBottom
        }

        if ([string]::IsNullOrWhiteSpace($value)) {
            if ($AllowEmpty) {
                return ''
            }

            [Spectre.Console.AnsiConsole]::MarkupLine('[red]A value is required. Please try again.[/]')
            continue
        }

        return $value
    }
}

function Write-Section {
    # Starts a new display section, discarding stale prompt-document context and
    # storing the section's documentation page for the next prompt's F1 help.
    param(
        [Parameter(Mandatory)][string]$Message,
        [Parameter()][string[]]$GuidanceLines,
        [Parameter()][string]$GuidanceDocRelativePath,
        [Parameter()][string]$GuidanceRef
    )

    Initialize-SpectreConsole
    $script:SetupCurrentSectionMessage = $Message
    Clear-SetupPromptDocContext
    $script:SetupGuidancePanelVisible = $false
    $interactive = $false
    try {
        $interactive = -not [Console]::IsInputRedirected -and -not [Console]::IsOutputRedirected
    }
    catch {
        $interactive = $false
    }
    if ($interactive) {
        [Spectre.Console.AnsiConsole]::Clear()
    }
    Write-SetupDashboard -Message $Message

    if (
        ($GuidanceLines -and @($GuidanceLines).Count -gt 0) -or
        -not [string]::IsNullOrWhiteSpace($GuidanceDocRelativePath)
    ) {
        Write-SetupGuidance `
            -Lines @($GuidanceLines) `
            -DocRelativePath $GuidanceDocRelativePath `
            -Ref $GuidanceRef `
            -Header "$Message guidance"
    }
}

function Add-SetupItemHelpGuidance {
    # Appends "Label: help" lines for items that have help, so the console can show what
    # each choice means. Returns the guidance unchanged when no help is supplied.
    [CmdletBinding()]
    [OutputType([object[]])]
    param(
        [Parameter()][AllowNull()][string[]]$PromptGuidanceLines,
        [Parameter(Mandatory)][string[]]$Items,
        [Parameter()][System.Collections.IDictionary]$ItemHelp
    )

    $lines = @($PromptGuidanceLines)
    if ($null -eq $ItemHelp -or $ItemHelp.Count -eq 0) { return $lines }
    foreach ($item in $Items) {
        if ($ItemHelp.Contains($item) -and -not [string]::IsNullOrWhiteSpace([string]$ItemHelp[$item])) {
            $lines += "$($item.Trim()): $($ItemHelp[$item])"
        }
    }
    return $lines
}

function Resolve-SetupMenuSection {
    [CmdletBinding()]
    [OutputType([object[]])]
    param(
        [Parameter(Mandatory)][string[]]$Items,
        [Parameter()][AllowEmptyCollection()][object[]]$MenuSections = @()
    )

    if ($MenuSections.Count -eq 0) { return @() }

    $resolvedSections = [System.Collections.Generic.List[object]]::new()
    $nextStartIndex = 0
    foreach ($section in $MenuSections) {
        $title = [string](Get-OptionalObjectPropertyValue -InputObject $section -PropertyName 'Title')
        $startText = [string](Get-OptionalObjectPropertyValue -InputObject $section -PropertyName 'StartIndex')
        $countText = [string](Get-OptionalObjectPropertyValue -InputObject $section -PropertyName 'ItemCount')
        $startIndex = 0
        $itemCount = 0
        if ([string]::IsNullOrWhiteSpace($title) -or
            -not [int]::TryParse($startText, [ref]$startIndex) -or
            -not [int]::TryParse($countText, [ref]$itemCount) -or
            $itemCount -lt 1 -or
            $startIndex -ne $nextStartIndex -or
            ($startIndex + $itemCount) -gt $Items.Count) {
            throw "Menu section $($resolvedSections.Count) must have a title and describe a contiguous, non-empty range in Items order (start '$startText', count '$countText', expected start $nextStartIndex, item count $($Items.Count))."
        }

        $columns = @()
        $rows = @()
        $columnsValue = Get-OptionalObjectPropertyValue -InputObject $section -PropertyName 'Columns'
        $layout = [string](Get-OptionalObjectPropertyValue -InputObject $section -PropertyName 'Layout')
        if ([string]::IsNullOrWhiteSpace($layout)) {
            $layout = if ($null -ne $columnsValue) { 'Table' } else { 'List' }
        }
        if ($layout -notin @('List', 'Table', 'Form', 'Tree')) {
            throw "Menu section '$title' has an unsupported layout '$layout'."
        }
        if (($layout -in @('List', 'Tree') -and $null -ne $columnsValue) -or
            ($layout -in @('Table', 'Form') -and $null -eq $columnsValue)) {
            throw "Menu section '$title' must define Columns only for a table or form layout."
        }
        if ($layout -in @('Table', 'Form')) {
            $columns = @($columnsValue | ForEach-Object { [string]$_ })
            if ($columns.Count -eq 0 -or $columns.Where({ [string]::IsNullOrWhiteSpace($_) }).Count -gt 0) {
                throw "Menu table section '$title' must have non-empty column names."
            }
            if ($layout -eq 'Form' -and $columns.Count -ne 2) {
                throw "Menu form section '$title' must have exactly two columns."
            }

            $rowsValue = Get-OptionalObjectPropertyValue -InputObject $section -PropertyName 'Rows'
            $rowList = [System.Collections.Generic.List[object]]::new()
            foreach ($row in @($rowsValue)) {
                $cellsValue = Get-OptionalObjectPropertyValue -InputObject $row -PropertyName 'Cells'
                $cells = @($cellsValue | ForEach-Object { if ($null -eq $_) { '' } else { [string]$_ } })
                if ($cells.Count -ne $columns.Count) {
                    throw "Every row in menu table section '$title' must have one cell for each column."
                }
                $rowActions = [System.Collections.Generic.List[object]]::new()
                $rowActionsValue = Get-OptionalObjectPropertyValue -InputObject $row -PropertyName 'Actions'
                foreach ($rowAction in @($rowActionsValue | Where-Object { $null -ne $_ })) {
                    $actionName = [string](Get-OptionalObjectPropertyValue -InputObject $rowAction -PropertyName 'Name')
                    if ($actionName -notin @('Remove', 'MoveUp', 'MoveDown', 'Suppress')) {
                        throw "Menu table section '$title' contains an unsupported row action '$actionName'."
                    }
                    $rowActions.Add([pscustomobject]@{
                            Name     = $actionName
                            Disabled = [bool](Get-OptionalObjectPropertyValue -InputObject $rowAction -PropertyName 'Disabled')
                        })
                }
                $canEditValue = Get-OptionalObjectPropertyValue -InputObject $row -PropertyName 'CanEdit'
                $canEdit = if ($null -eq $canEditValue) { $true } else { [bool]$canEditValue }
                $rowList.Add([pscustomobject]@{
                        Cells   = $cells
                        CanEdit = $canEdit
                        Actions = @($rowActions.ToArray())
                    })
            }
            $rows = @($rowList.ToArray())
            if ($rows.Count -ne $itemCount) {
                throw "Menu table section '$title' must have one row for each choice."
            }
        }
        elseif ($layout -eq 'Tree') {
            $rowsValue = Get-OptionalObjectPropertyValue -InputObject $section -PropertyName 'Rows'
            $rowList = [System.Collections.Generic.List[object]]::new()
            $previousDepth = 0
            foreach ($row in @($rowsValue)) {
                if ($null -eq $row) {
                    throw "Menu tree section '$title' cannot contain a null row."
                }

                $depthText = [string](Get-OptionalObjectPropertyValue -InputObject $row -PropertyName 'Depth')
                $depth = 0
                if (-not [int]::TryParse($depthText, [ref]$depth) -or
                    $depth -lt 1 -or
                    ($rowList.Count -eq 0 -and $depth -ne 1) -or
                    ($rowList.Count -gt 0 -and $depth -gt ($previousDepth + 1))) {
                    throw "Menu tree section '$title' must have valid, contiguous hierarchy depths starting at 1."
                }

                $rowActions = [System.Collections.Generic.List[object]]::new()
                $rowActionsValue = Get-OptionalObjectPropertyValue -InputObject $row -PropertyName 'Actions'
                foreach ($rowAction in @($rowActionsValue | Where-Object { $null -ne $_ })) {
                    $actionName = [string](Get-OptionalObjectPropertyValue -InputObject $rowAction -PropertyName 'Name')
                    if ($actionName -notin @('Remove', 'MoveUp', 'MoveDown', 'Suppress')) {
                        throw "Menu tree section '$title' contains an unsupported row action '$actionName'."
                    }
                    $rowActions.Add([pscustomobject]@{
                            Name     = $actionName
                            Disabled = [bool](Get-OptionalObjectPropertyValue -InputObject $rowAction -PropertyName 'Disabled')
                        })
                }

                $rowList.Add([pscustomobject]@{
                        Depth        = $depth
                        Icon         = [string](Get-OptionalObjectPropertyValue -InputObject $row -PropertyName 'Icon')
                        Marker       = [string](Get-OptionalObjectPropertyValue -InputObject $row -PropertyName 'Marker')
                        ConsoleLabel = [string](Get-OptionalObjectPropertyValue -InputObject $row -PropertyName 'ConsoleLabel')
                        CanEdit      = if ($null -eq (Get-OptionalObjectPropertyValue -InputObject $row -PropertyName 'CanEdit')) {
                            $true
                        }
                        else {
                            [bool](Get-OptionalObjectPropertyValue -InputObject $row -PropertyName 'CanEdit')
                        }
                        Actions      = @($rowActions.ToArray())
                    })
                $previousDepth = $depth
            }
            $rows = @($rowList.ToArray())
            if ($rows.Count -ne $itemCount) {
                throw "Menu tree section '$title' must have one row for each choice."
            }
        }

        $resolvedSections.Add([pscustomobject]@{
            Title      = $title
            StartIndex = $startIndex
            ItemCount  = $itemCount
            IsAction   = [bool](Get-OptionalObjectPropertyValue -InputObject $section -PropertyName 'IsAction')
            Layout     = $layout
            Columns    = $columns
            Rows       = $rows
        })
        $nextStartIndex += $itemCount
    }

    if ($nextStartIndex -ne $Items.Count) {
        throw 'Menu sections must cover every item in Items exactly once.'
    }

    return @($resolvedSections.ToArray())
}

function Get-SetupMenuActionRole {
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][string]$Label)

    switch -Regex ($Label.Trim()) {
        '^(?:<\s*)?Back(?:\b|$)' { return 'navigation' }
        '^(?:Cancel|Exit)(?:\b|$)' { return 'navigation' }
        '^(?:Add|New|Create|Done|Finish|Next|Continue|Apply|Save|Yes)(?:\b|$)' { return 'primary' }
        '^(?:Remove|Delete)(?:\b|$)' { return 'destructive' }
        '^No(?:\b|$)' { return 'secondary' }
        default { return 'secondary' }
    }
}

function Get-SetupMenuRowAction {
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param([Parameter()][AllowNull()][object]$Selection)

    if ($null -eq $Selection -or
        [string](Get-OptionalObjectPropertyValue -InputObject $Selection -PropertyName 'Kind') -cne 'RowAction') {
        return $null
    }

    $index = -1
    $indexValue = Get-OptionalObjectPropertyValue -InputObject $Selection -PropertyName 'Index'
    $action = [string](Get-OptionalObjectPropertyValue -InputObject $Selection -PropertyName 'Action')
    if ($null -eq $indexValue -or -not [int]::TryParse([string]$indexValue, [ref]$index) -or $index -lt 0 -or
        $action -notin @('Remove', 'MoveUp', 'MoveDown', 'Suppress')) {
        throw 'A table row action result must include a valid index and supported action.'
    }

    return [pscustomobject]@{ Index = $index; Action = $action }
}

function Resolve-SetupMultiSelectionChoice {
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][AllowEmptyCollection()][string[]]$Items,
        [Parameter()][AllowEmptyCollection()][string[]]$SelectedItems = @()
    )

    $uniqueItems = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::Ordinal)
    foreach ($item in $Items) {
        if (-not $uniqueItems.Add($item)) {
            throw 'Multi-selection menu item labels must be unique.'
        }
    }
    foreach ($selectedItem in $SelectedItems) {
        if (-not $uniqueItems.Contains($selectedItem)) {
            throw "Selected item '$selectedItem' is not present in the multi-selection menu."
        }
    }

    return [pscustomobject]@{
        Items         = @($Items)
        SelectedItems = @($SelectedItems)
    }
}

function Select-FromMenu {
    <#
    .SYNOPSIS
        Interactive console menu selection using Spectre.Console.

    .DESCRIPTION
        Arrow keys move, Enter selects, and search is enabled automatically for long lists.
        Returns a zero-based index into Items, or null for no items or an
        unrecognized prompt result. A single item is still presented as a menu.
        Returns a zero-based index into Items, or a row-action result when a table
        action is invoked. Explicit Back choices throw the wizard navigation marker
        rather than returning an index. Escape returns to the previous setup menu or step, or
        cancels when there is no parent. Literal labels are escaped for display;
        Unsectioned duplicate labels resolve to their first match. Sectioned menus
        preserve the selected item index even when labels are identical or shortened
        for display. A single guidance panel is always visible; nested menus
        preserve an existing panel. Console input mode restoration is attempted after
        selection, including prompt failure.
    .PARAMETER ShowProductBrand
        Displays the green Unicode-art product mark beside the ALM4Dataverse name and
        version below the setup header. The name and version are on separate lines
        with a blank line between. Source-checkout runs display Development when no
        release version is injected.
    .PARAMETER PreserveExistingContent
        Prevents the usual section redraw before showing this prompt.
    .PARAMETER SkipPromptGuidance
        Skips prompt-specific guidance when a section panel is already visible. If no
        panel is present, concise default menu guidance is still shown.
    .PARAMETER ActionItems
        Places matching choices in a separate action group after a grey separator.
        Actions use a shared semantic role for styling; results still map to their
        original Items indexes. Browser setup renders them as buttons.
    .PARAMETER DimItems
        Displays matching choices in grey. Callers remain responsible for preventing
        unavailable choices from running.
    .PARAMETER MenuSections
        Optional ordered sections that describe contiguous ranges of Items. Each
        section has Title, StartIndex, ItemCount and optional IsAction properties.
        Sections must cover every item exactly once; their order is the display order.
        Action sections render as controls in the browser and as a separate Spectre
        selection group in the console. This can place actions before and after records.
        Set Layout to Tree and provide Rows with Depth and optional Icon, Marker,
        ConsoleLabel, CanEdit and Actions properties to render nested choices. ConsoleLabel
        can shorten long console rows while browser labels keep their full detail. Set
        CanEdit to false when a row has no edit callback; the browser omits its Edit
        affordance. Tree and table rows may define Remove, MoveUp, MoveDown or Suppress
        actions; the browser renders these beside the primary row edit action. Set Layout
        to Form for read-only fields.
    .PARAMETER ItemStyles
        Optional map from original item text to a Spectre style applied after escaping.
        Use it to distinguish nested menu levels. Top-level choices render in bright
        white when no map is supplied; with a map, only listed choices and action items
        receive an explicit style, so deeper rows can keep the terminal default.
        DimItems takes precedence.
    .PARAMETER ActionSectionTitle
        Separator text preceding the optional action group.
    .PARAMETER ActionSectionFirst
        Renders the action group before the normal choices.
    .PARAMETER ItemHelp
        Optional map from item text to one short sentence explaining the choice. The
        browser shows it under the item. Spectre's selection prompt cannot react to the
        highlighted row, so the console lists the sentences in the guidance panel.
    #>

    [CmdletBinding()]
    [OutputType([object])]
    param(
        [Parameter(Mandatory)][string]$Title,
        [Parameter(Mandatory)][AllowEmptyCollection()][string[]]$Items,
        [Parameter()][string[]]$PromptGuidanceLines,
        [Parameter()][string]$PromptGuidanceDocRelativePath,
        [Parameter()][string]$PromptGuidanceRef,
        [Parameter()][switch]$ShowProductBrand,
        [Parameter()][switch]$PreserveExistingContent,
        [Parameter()][switch]$SkipPromptGuidance,
        [Parameter()][string[]]$ActionItems = @(),
        [Parameter()][string]$ActionSectionTitle = '---',
        [Parameter()][switch]$ActionSectionFirst,
        [Parameter()][string[]]$DimItems = @(),
        [Parameter()][AllowEmptyCollection()][object[]]$MenuSections = @(),
        [Parameter()][System.Collections.IDictionary]$ItemStyles,
        [Parameter()][System.Collections.IDictionary]$ItemHelp
    )

    if ($Items.Count -eq 0) { return $null }
    $resolvedMenuSections = @(Resolve-SetupMenuSection -Items $Items -MenuSections $MenuSections)
    if ($resolvedMenuSections.Count -gt 0 -and ($ActionItems.Count -gt 0 -or $ActionSectionFirst)) {
        throw 'MenuSections cannot be combined with ActionItems or ActionSectionFirst.'
    }

    Initialize-SpectreConsole

    $PromptGuidanceLines = Add-SetupItemHelpGuidance -PromptGuidanceLines $PromptGuidanceLines -Items $Items -ItemHelp $ItemHelp

    $originalTreatControlCAsInput = $null
    $canRestoreTreatControlCAsInput = $false
    try {
        $originalTreatControlCAsInput = [Console]::TreatControlCAsInput
        [Console]::TreatControlCAsInput = $false
        $canRestoreTreatControlCAsInput = $true
    }
    catch {
        $canRestoreTreatControlCAsInput = $false
    }

    Write-SetupPromptFrame `
        -PromptText $Title `
        -PromptKind 'Menu' `
        -PromptGuidanceLines $PromptGuidanceLines `
        -PromptGuidanceDocRelativePath $PromptGuidanceDocRelativePath `
        -PromptGuidanceRef $PromptGuidanceRef `
        -ShowProductBrand:$ShowProductBrand `
        -PreserveExistingContent:$PreserveExistingContent `
        -SkipPromptGuidance:$SkipPromptGuidance

    $effectiveItems = @($Items)
    Write-SetupDebug -Message "Select-FromMenu title='$Title' items=$($Items.Count)"
    if (Test-SetupDebugEnabled) {
        for ($debugIndex = 0; $debugIndex -lt $effectiveItems.Count; $debugIndex++) {
            Write-SetupDebug -Message "  [$debugIndex] $($effectiveItems[$debugIndex])"
        }
    }

    $prompt = [Spectre.Console.SelectionPrompt[string]]::new()
    $prompt.HighlightStyle = [Spectre.Console.Style]::Parse('bold white on blue')
    $prompt.MoreChoicesText = ''
    $prompt.WrapAround = ($effectiveItems.Count -gt 1)
    $sectionActionByIndex = [bool[]]::new($effectiveItems.Count)
    if ($resolvedMenuSections.Count -gt 0) {
        foreach ($section in $resolvedMenuSections) {
            if ($section.IsAction) {
                for ($sectionIndex = $section.StartIndex; $sectionIndex -lt ($section.StartIndex + $section.ItemCount); $sectionIndex++) {
                    $sectionActionByIndex[$sectionIndex] = $true
                }
            }
        }
    }
    $hasActionSection = if ($resolvedMenuSections.Count -gt 0) {
        @($resolvedMenuSections | Where-Object IsAction).Count -gt 0
    }
    else {
        @($effectiveItems | Where-Object { $ActionItems -contains $_ }).Count -gt 0
    }
    $hasSetupSection = if ($resolvedMenuSections.Count -gt 0) {
        @($resolvedMenuSections | Where-Object { -not $_.IsAction }).Count -gt 0
    }
    else {
        $hasActionSection -and @($effectiveItems | Where-Object { $ActionItems -notcontains $_ }).Count -gt 0
    }
    $sectionCount = if ($resolvedMenuSections.Count -gt 0) {
        $resolvedMenuSections.Count
    }
    elseif ($hasActionSection) {
        1 + [int]$hasSetupSection
    }
    else {
        0
    }
    $tableSectionCount = @($resolvedMenuSections | Where-Object { @($_.Columns).Count -gt 0 }).Count
    $displayItemCount = $effectiveItems.Count + $sectionCount + $tableSectionCount

    $availableMenuRows = 10
    try {
        $windowTop = [Console]::WindowTop
        $windowHeight = [Console]::WindowHeight
        $cursorTop = [Console]::CursorTop
        $visibleWindowBottom = $windowTop + [Math]::Max($windowHeight, 1)
        $reservedRows = 4
        $availableMenuRows = [Math]::Max($visibleWindowBottom - $cursorTop - $reservedRows, 1)
    }
    catch {
        $availableMenuRows = 10
    }

    $prompt.PageSize = [Math]::Min([Math]::Max($displayItemCount, 1), $availableMenuRows)

    $searchEnabled = $effectiveItems.Count -gt 8
    if ($searchEnabled) {
        $prompt.SearchEnabled = $true
        $prompt.SearchPlaceholderText = '[grey]Start typing to filter options[/]'
    }

    $effectiveDisplayItems = @()
    $setupDisplayItems = @()
    $actionDisplayItems = @()
    $tableRowsByIndex = @{}
    $treeRowsByIndex = @{}
    $formattedTableHeadersBySection = @{}
    foreach ($sectionIndex in 0..($resolvedMenuSections.Count - 1)) {
        if ($resolvedMenuSections.Count -eq 0) { break }
        $section = $resolvedMenuSections[$sectionIndex]
        if ($section.Layout -eq 'Tree') {
            for ($treeRowIndex = 0; $treeRowIndex -lt $section.ItemCount; $treeRowIndex++) {
                $treeRowsByIndex[$section.StartIndex + $treeRowIndex] = $section.Rows[$treeRowIndex]
            }
            continue
        }
        if (@($section.Columns).Count -eq 0) { continue }

        $displayColumns = @($section.Columns)
        if ($section.Layout -eq 'Form') {
            $displayColumns += 'Edit'
        }
        $widths = [int[]]::new($displayColumns.Count)
        for ($columnIndex = 0; $columnIndex -lt $displayColumns.Count; $columnIndex++) {
            $widths[$columnIndex] = [Math]::Min(([string]$displayColumns[$columnIndex]).Length, 32)
            foreach ($row in $section.Rows) {
                if ($columnIndex -lt $section.Columns.Count) {
                    $widths[$columnIndex] = [Math]::Max(
                        $widths[$columnIndex],
                        [Math]::Min(([string]$row.Cells[$columnIndex]).Length, 32)
                    )
                }
            }
            $widths[$columnIndex] = [Math]::Max($widths[$columnIndex], 8)
        }

        $availableWidth = 116
        try {
            $availableWidth = [Math]::Max([Console]::WindowWidth - 8, 48)
        }
        catch {
            $availableWidth = 108
        }
        $separatorWidth = 3 * [Math]::Max($displayColumns.Count - 1, 0)
        while (($widths | Measure-Object -Sum).Sum + $separatorWidth -gt $availableWidth) {
            $largestColumn = -1
            for ($columnIndex = 0; $columnIndex -lt $widths.Count; $columnIndex++) {
                if ($widths[$columnIndex] -gt 8 -and
                    ($largestColumn -lt 0 -or $widths[$columnIndex] -gt $widths[$largestColumn])) {
                    $largestColumn = $columnIndex
                }
            }
            if ($largestColumn -lt 0) { break }
            $widths[$largestColumn]--
        }

        $formatCells = {
            param([string[]]$Cells)
            $formattedCells = [System.Collections.Generic.List[string]]::new()
            for ($columnIndex = 0; $columnIndex -lt $widths.Count; $columnIndex++) {
                $cell = ([string]$Cells[$columnIndex] -replace '\s+', ' ').Trim()
                if ($cell.Length -gt $widths[$columnIndex]) {
                    $cell = if ($widths[$columnIndex] -gt 3) {
                        $cell.Substring(0, $widths[$columnIndex] - 3) + '...'
                    }
                    else {
                        $cell.Substring(0, $widths[$columnIndex])
                    }
                }
                $formattedCells.Add($cell.PadRight($widths[$columnIndex]))
            }
            return $formattedCells -join ' | '
        }.GetNewClosure()
        $formattedTableHeadersBySection[$sectionIndex] = & $formatCells $displayColumns
        for ($tableRowIndex = 0; $tableRowIndex -lt $section.ItemCount; $tableRowIndex++) {
            $displayCells = @($section.Rows[$tableRowIndex].Cells)
            if ($section.Layout -eq 'Form') {
                $displayCells += 'Edit'
            }
            $tableRowsByIndex[$section.StartIndex + $tableRowIndex] = & $formatCells $displayCells
        }
    }

    for ($effectiveIndex = 0; $effectiveIndex -lt $effectiveItems.Count; $effectiveIndex++) {
        $item = $effectiveItems[$effectiveIndex]
        $isActionItem = if ($resolvedMenuSections.Count -gt 0) {
            $sectionActionByIndex[$effectiveIndex]
        }
        else {
            $ActionItems -contains $item
        }
        $displayText = if ($treeRowsByIndex.ContainsKey($effectiveIndex)) {
            $treeRow = $treeRowsByIndex[$effectiveIndex]
            $marker = if ([string]::IsNullOrWhiteSpace([string]$treeRow.Marker)) { '-' } else { [string]$treeRow.Marker }
            $treeLabel = if ([string]::IsNullOrWhiteSpace([string]$treeRow.ConsoleLabel)) { $item } else { [string]$treeRow.ConsoleLabel }
            ('  ' * [int]$treeRow.Depth) + "$marker $treeLabel"
        }
        elseif ($tableRowsByIndex.ContainsKey($effectiveIndex)) {
            [string]$tableRowsByIndex[$effectiveIndex]
        }
        else {
            [string]$item
        }
        $displayItem = [string](ConvertTo-SpectreMarkupLiteral -Text $displayText)
        if ($searchEnabled) {
            # Spectre's search highlight rebuilds choice markup without restoring
            # escaped brackets, turning them into style tags that abort the prompt.
            # Full-width look-alikes keep literal brackets readable and safe.
            $displayItem = $displayItem.Replace('[[', '［').Replace(']]', '］')
        }
        if ($DimItems -contains $item) {
            $displayItem = "[grey]$displayItem[/]"
        }
        elseif ($null -ne $ItemStyles -and $ItemStyles.Contains($item)) {
            $itemStyle = [string]$ItemStyles[$item]
            if (-not [string]::IsNullOrWhiteSpace($itemStyle)) {
                $displayItem = "[$itemStyle]$displayItem[/]"
            }
        }
        elseif ($hasActionSection -and $isActionItem) {
            $actionRole = Get-SetupMenuActionRole -Label $item
            $actionStyle = switch ($actionRole) {
                'primary' { 'bold springgreen2' }
                'destructive' { 'bold red' }
                'navigation' { 'grey' }
                default { 'white' }
            }
            $displayItem = "[$actionStyle]$displayItem[/]"
        }
        elseif ($null -eq $ItemStyles) {
            $displayItem = "[white]$displayItem[/]"
        }
        if ($hasActionSection -and $isActionItem) {
            $actionDisplayItems += $displayItem
        }
        else {
            $setupDisplayItems += $displayItem
        }
        $effectiveDisplayItems += $displayItem
    }

    # Keep shortened console labels readable while preserving a stable prompt value per item.
    $displayCollisionByIndex = [bool[]]::new($effectiveDisplayItems.Count)
    for ($leftIndex = 0; $leftIndex -lt $effectiveDisplayItems.Count; $leftIndex++) {
        for ($rightIndex = $leftIndex + 1; $rightIndex -lt $effectiveDisplayItems.Count; $rightIndex++) {
            if ($effectiveDisplayItems[$leftIndex] -ceq $effectiveDisplayItems[$rightIndex] -and
                $effectiveItems[$leftIndex] -cne $effectiveItems[$rightIndex]) {
                $displayCollisionByIndex[$leftIndex] = $true
                $displayCollisionByIndex[$rightIndex] = $true
            }
        }
    }
    for ($effectiveIndex = 0; $effectiveIndex -lt $displayCollisionByIndex.Count; $effectiveIndex++) {
        if ($displayCollisionByIndex[$effectiveIndex]) {
            $effectiveDisplayItems[$effectiveIndex] += " (option #$($effectiveIndex + 1))"
        }
    }

    $promptChoiceValues = @()
    $promptChoiceIndexByValue = @{}
    $promptChoiceDisplayByValue = @{}
    if ($resolvedMenuSections.Count -gt 0) {
        $promptChoiceValues = [string[]]::new($effectiveItems.Count)
        for ($effectiveIndex = 0; $effectiveIndex -lt $effectiveItems.Count; $effectiveIndex++) {
            $choiceValue = "__ALM4DATAVERSE_MENU_ITEM_$effectiveIndex"
            $promptChoiceValues[$effectiveIndex] = $choiceValue
            $promptChoiceIndexByValue[$choiceValue] = $effectiveIndex
            $promptChoiceDisplayByValue[$choiceValue] = $effectiveDisplayItems[$effectiveIndex]
        }
        $prompt.Converter = ConvertTo-SetupMenuChoiceConverter -DisplayByValue $promptChoiceDisplayByValue
    }

    if ($resolvedMenuSections.Count -gt 1) {
        foreach ($section in $resolvedMenuSections) {
            $sectionTitle = "[bold]$(ConvertTo-SpectreMarkupLiteral -Text $section.Title)[/]"
            if ($formattedTableHeadersBySection.ContainsKey([array]::IndexOf($resolvedMenuSections, $section))) {
                $sectionIndex = [array]::IndexOf($resolvedMenuSections, $section)
                $header = ConvertTo-SpectreMarkupLiteral -Text $formattedTableHeadersBySection[$sectionIndex]
                $sectionTitle += [Environment]::NewLine + "[grey]$header[/]"
            }
            $sectionGroup = $prompt.AddChoice($sectionTitle)
            for ($sectionIndex = $section.StartIndex; $sectionIndex -lt ($section.StartIndex + $section.ItemCount); $sectionIndex++) {
                [void]$sectionGroup.AddChild($promptChoiceValues[$sectionIndex])
            }
        }
    }
    elseif ($resolvedMenuSections.Count -eq 1) {
        for ($effectiveIndex = 0; $effectiveIndex -lt $effectiveItems.Count; $effectiveIndex++) {
            [void]$prompt.AddChoice($promptChoiceValues[$effectiveIndex])
        }
    }
    elseif ($hasActionSection -and $effectiveItems.Count -gt 1) {
        $actionGroupTitle = "[grey]$(ConvertTo-SpectreMarkupLiteral -Text $ActionSectionTitle)[/]"
        $setupGroupTitle = '[bold]Setup steps[/]'
        if ($ActionSectionFirst) {
            $actionGroup = $prompt.AddChoice($actionGroupTitle)
            foreach ($displayItem in $actionDisplayItems) {
                [void]$actionGroup.AddChild($displayItem)
            }
            if ($hasSetupSection) {
                $setupGroup = $prompt.AddChoice($setupGroupTitle)
                foreach ($displayItem in $setupDisplayItems) {
                    [void]$setupGroup.AddChild($displayItem)
                }
            }
        }
        else {
            if ($hasSetupSection) {
                $setupGroup = $prompt.AddChoice($setupGroupTitle)
                foreach ($displayItem in $setupDisplayItems) {
                    [void]$setupGroup.AddChild($displayItem)
                }
            }
            $actionGroup = $prompt.AddChoice($actionGroupTitle)
            foreach ($displayItem in $actionDisplayItems) {
                [void]$actionGroup.AddChild($displayItem)
            }
        }
    }
    else {
        foreach ($displayItem in $effectiveDisplayItems) {
            [void]$prompt.AddChoice($displayItem)
        }
    }

    Show-SetupStatusBarAtBottom -PromptKind 'Menu' -SearchEnabled:$prompt.SearchEnabled

    try {
        $selectedPromptValue = Show-SetupPromptWithInterruptHandling `
            -Prompt $prompt `
            -ReturnNullAtNavigationMenuOnEscape
        $selectedDisplayValue = if ($promptChoiceDisplayByValue.ContainsKey([string]$selectedPromptValue)) {
            [string]$promptChoiceDisplayByValue[[string]$selectedPromptValue]
        }
        else {
            [string]$selectedPromptValue
        }
        Write-SetupDebug -Message "Interactive setup prompt returned: '$selectedDisplayValue'"

        $selectedEffectiveIndex = -1
        if ($promptChoiceValues.Count -gt 0) {
            $selectedPromptValueKey = [string]$selectedPromptValue
            if ($promptChoiceIndexByValue.ContainsKey($selectedPromptValueKey)) {
                $selectedEffectiveIndex = [int]$promptChoiceIndexByValue[$selectedPromptValueKey]
            }
        }
        else {
            for ($effectiveIndex = 0; $effectiveIndex -lt $effectiveDisplayItems.Count; $effectiveIndex++) {
                if ($effectiveDisplayItems[$effectiveIndex] -ceq $selectedDisplayValue -or
                    $effectiveItems[$effectiveIndex] -ceq $selectedDisplayValue -or
                    (ConvertTo-SpectreMarkupLiteral -Text $effectiveItems[$effectiveIndex]) -ceq $selectedDisplayValue) {
                    $selectedEffectiveIndex = $effectiveIndex
                    break
                }
            }
        }

        if ($selectedEffectiveIndex -lt 0) {
            Write-SetupDebug -Message "SelectionPrompt display value '$selectedDisplayValue' did not map to a known item."
            return $null
        }

        $selectedValue = [string]$effectiveItems[$selectedEffectiveIndex]
        Write-SetupDebug -Message "SelectionPrompt selected value: '$selectedValue'"

        $isBackSelection = ($selectedValue -eq 'Back' -or $selectedValue -like '< Back*')
        if ($isBackSelection) {
            Request-SetupWizardBack
        }

        if ($null -eq $selectedValue) {
            return $null
        }

        Write-SetupDebug -Message "Returning menu index $selectedEffectiveIndex for value '$selectedValue'"
        return $selectedEffectiveIndex
    }
    finally {
        Clear-SetupStatusBarAtBottom

        if ($canRestoreTreatControlCAsInput) {
            try {
                [Console]::TreatControlCAsInput = $originalTreatControlCAsInput
            }
            catch {
                Write-Verbose 'Could not restore console input settings; continuing cleanup.'
            }
        }
    }
}

function Read-MultilineText {
    <#
    .SYNOPSIS
        Reads a multi-line value terminated by a line containing only a period.
    .DESCRIPTION
        Use for XML, FetchXML and other structured text that cannot fit on one line.
        The current value is shown before input; typing only the terminator keeps it
        when a default exists. AllowEmpty returns a blank value. Escape cancels the
        prompt through the normal setup navigation contract.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][string]$Prompt,
        [Parameter()][string]$DefaultValue,
        [Parameter()][string[]]$PromptGuidanceLines,
        [Parameter()][string]$PromptGuidanceDocRelativePath,
        [Parameter()][string]$PromptGuidanceRef,
        [Parameter()][switch]$AllowEmpty
    )

    Initialize-SpectreConsole
    if ([string]::IsNullOrWhiteSpace($Prompt)) {
        throw 'Read-MultilineText received an empty prompt label.'
    }

    while ($true) {
        Write-SetupPromptFrame `
            -PromptText $Prompt `
            -PromptKind 'Multiline' `
            -PromptGuidanceLines $PromptGuidanceLines `
            -PromptGuidanceDocRelativePath $PromptGuidanceDocRelativePath `
            -PromptGuidanceRef $PromptGuidanceRef
        if (-not [string]::IsNullOrWhiteSpace($DefaultValue)) {
            Show-SetupFilePreview -Path 'Current value' -Content $DefaultValue
        }
        [Spectre.Console.AnsiConsole]::MarkupLine('[grey]Enter one line at a time. Finish with a line containing only a period (.).[/]')

        $lines = [System.Collections.Generic.List[string]]::new()
        Show-SetupStatusBarAtBottom -PromptKind 'Multiline'
        try {
            while ($true) {
                $line = Invoke-SetupPromptWithEscapeNavigation -ArgumentList @('| ') -ScriptBlock {
                    param($linePrompt)
                    Read-Host $linePrompt
                }
                if ($null -eq $line) {
                    $line = ''
                }
                if ($line -eq '.') {
                    break
                }
                $lines.Add([string]$line)
            }
        }
        finally {
            Clear-SetupStatusBarAtBottom
        }

        $value = ($lines -join [Environment]::NewLine).Trim()
        if ([string]::IsNullOrWhiteSpace($value)) {
            if (-not [string]::IsNullOrWhiteSpace($DefaultValue)) {
                return $DefaultValue
            }
            if ($AllowEmpty) {
                return ''
            }
            [Spectre.Console.AnsiConsole]::MarkupLine('[red]A value is required. Please try again.[/]')
            continue
        }
        return $value
    }
}

function Select-MultipleFromMenu {
    <#
    .SYNOPSIS
        Selects multiple choices with Spectre.Console or the browser checkbox prompt.
    .DESCRIPTION
        Returns an object with the selected item labels and a cancellation flag.
        Enter accepts the current selection, including an accepted empty selection that
        clears every assignment. Escape navigates back or cancels according to the
        active setup context and keeps the original selection with Cancelled set.
        Item labels must be unique.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][string]$Title,
        [Parameter(Mandatory)][AllowEmptyCollection()][string[]]$Items,
        [Parameter()][AllowEmptyCollection()][string[]]$SelectedItems = @(),
        [Parameter()][string[]]$PromptGuidanceLines,
        [Parameter()][string]$PromptGuidanceDocRelativePath,
        [Parameter()][string]$PromptGuidanceRef,
        [Parameter()][switch]$PreserveExistingContent
    )

    $choices = Resolve-SetupMultiSelectionChoice -Items $Items -SelectedItems $SelectedItems

    if ($choices.Items.Count -eq 0) {
        return [pscustomobject]@{ Items = @(); Cancelled = $false }
    }

    Initialize-SpectreConsole
    Write-SetupPromptFrame `
        -PromptText $Title `
        -PromptKind 'MultiSelect' `
        -PromptGuidanceLines $PromptGuidanceLines `
        -PromptGuidanceDocRelativePath $PromptGuidanceDocRelativePath `
        -PromptGuidanceRef $PromptGuidanceRef `
        -PreserveExistingContent:$PreserveExistingContent

    try {
        $prompt = [Spectre.Console.MultiSelectionPrompt[string]]::new()
        $prompt.HighlightStyle = [Spectre.Console.Style]::Parse('bold white on blue')
        $prompt.InstructionsText = '[grey](Press <space> to toggle a choice and <enter> to accept)[/]'
        $prompt.MoreChoicesText = ''
        $prompt.Required = $false
        $prompt.PageSize = [Math]::Min([Math]::Max($choices.Items.Count, 1), 10)
        Show-SetupStatusBarAtBottom -PromptKind 'MultiSelect'
        $selectedItemSet = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::Ordinal)
        foreach ($selectedItem in $choices.SelectedItems) {
            [void]$selectedItemSet.Add($selectedItem)
        }
        foreach ($item in $choices.Items) {
            $choice = $prompt.AddChoice($item)
            if ($selectedItemSet.Contains($item)) {
                [void]$choice.Select()
            }
        }

        $promptResult = Show-SetupPromptWithInterruptHandling `
            -Prompt $prompt `
            -ReturnNullAtNavigationMenuOnEscape `
            -PreserveResultObject
        if ($null -eq $promptResult) {
            return [pscustomobject]@{ Items = @($choices.SelectedItems); Cancelled = $true }
        }

        # The result object keeps an accepted empty selection distinct from Escape.
        return [pscustomobject]@{
            Items     = @($promptResult.Value | ForEach-Object { [string]$_ })
            Cancelled = $false
        }
    }
    finally {
        Clear-SetupStatusBarAtBottom
    }
}

function Read-YesNo {
    # Returns a boolean with Yes as the default unless DefaultNo; Escape navigates
    # back and the status bar is cleared on prompt failure.
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory)][string]$Prompt,
        [Parameter()][string[]]$PromptGuidanceLines,
        [Parameter()][string]$PromptGuidanceDocRelativePath,
        [Parameter()][string]$PromptGuidanceRef,
        [Parameter()][switch]$DefaultNo
    )

    Initialize-SpectreConsole
    if ([string]::IsNullOrWhiteSpace($Prompt)) {
        throw 'Read-YesNo received an empty prompt label. This would create an ambiguous input prompt.'
    }

    Write-SetupPromptFrame `
        -PromptText $Prompt `
        -PromptKind 'YesNo' `
        -PromptGuidanceLines $PromptGuidanceLines `
        -PromptGuidanceDocRelativePath $PromptGuidanceDocRelativePath `
        -PromptGuidanceRef $PromptGuidanceRef
    Show-SetupStatusBarAtBottom -PromptKind 'YesNo'
    try {
        $promptText = Get-SetupPromptInlineText -PromptKind 'YesNo' -PromptText $Prompt
        $defaultValue = -not $DefaultNo
        return Invoke-SetupPromptWithEscapeNavigation -ArgumentList @($promptText, $defaultValue) -ScriptBlock {
            param($confirmPromptText, $confirmDefaultValue)
            [Spectre.Console.AnsiConsole]::Confirm($confirmPromptText, $confirmDefaultValue)
        }
    }
    finally {
        Clear-SetupStatusBarAtBottom
    }
}

function Read-SetupApplyConfirmation {
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory)][string]$Prompt,
        [Parameter(Mandatory)][object]$ActionPlan,
        [Parameter(Mandatory)][System.Collections.IDictionary]$Context,
        [Parameter()][AllowEmptyCollection()][string[]]$PlanNotes = @(),
        [Parameter()][AllowEmptyCollection()][string[]]$Warnings = @()
    )

    $guidance = [System.Collections.Generic.List[string]]::new()
    foreach ($key in $Context.Keys) {
        $value = [string]$Context[$key]
        if (-not [string]::IsNullOrWhiteSpace($value)) {
            $guidance.Add("$key`: $value")
        }
    }
    foreach ($note in $PlanNotes) {
        if (-not [string]::IsNullOrWhiteSpace($note)) {
            $guidance.Add($note)
        }
    }

    $guidance.Add('Changes from Preview:')
    foreach ($group in $ActionPlan.Groups) {
        foreach ($targetGroup in $group.Targets) {
            foreach ($item in $targetGroup.Items) {
                $actionDescription = [string]$item.Summary
                if (
                    -not [string]::IsNullOrWhiteSpace([string]$item.Details) -and
                    [string]$item.Details -ne [string]$item.Summary
                ) {
                    $actionDescription += " Details: $($item.Details)"
                }
                $guidance.Add("$($group.Name) > $($targetGroup.Name) > $($item.OperationName): $actionDescription")
            }
        }
    }
    foreach ($warning in $Warnings) {
        if (-not [string]::IsNullOrWhiteSpace($warning)) {
            $guidance.Add($warning)
        }
    }

    return Read-YesNo -Prompt $Prompt -PromptGuidanceLines $guidance.ToArray() -DefaultNo
}

function ConvertFrom-GitRefToBranchName {
    # Only local-head refs are shortened; tags, remote refs and plain names pass through.
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Ref
    )

    if ($Ref -match '^refs/heads/(.+)$') {
        return $Matches[1]
    }
    return $Ref
}

function ConvertTo-UrlSafeName {
    <#
    .SYNOPSIS
        Converts a name to a URL-safe format for use in federated identity credential names.

    .DESCRIPTION
        Replaces characters that are not safe in URL segments with hyphens.
        Allowed characters are: A-Z, a-z, 0-9, and hyphens.
        Collapses repeated hyphens and trims edge hyphens. The result may be empty
        and is not guaranteed unique; this helper does not validate provider limits.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Name
    )

    $safeName = $Name -replace '[^a-zA-Z0-9-]', '-'
    $safeName = $safeName -replace '-+', '-'
    $safeName = $safeName.Trim('-')

    return $safeName
}

function ConvertTo-NormalizedEnvironmentUrl {
    <#
    .SYNOPSIS
        Produces an authority-only HTTP(S) environment URL for identity comparisons.
    .DESCRIPTION
        Blank input returns null. Absolute HTTP(S) URLs lose path, query and fragment.
        Invalid URLs or other schemes are only trimmed, including trailing slashes;
        this normalization is deliberately not URL validation.
    #>
    [CmdletBinding()]
    param(
        [Parameter()][string]$Url
    )

    if ([string]::IsNullOrWhiteSpace($Url)) {
        return $null
    }

    $trimmedUrl = $Url.Trim()
    $uri = $null
    if (-not [System.Uri]::TryCreate($trimmedUrl, [System.UriKind]::Absolute, [ref]$uri)) {
        return $trimmedUrl.TrimEnd('/')
    }

    if ($uri.Scheme -notin @('http', 'https')) {
        return $trimmedUrl.TrimEnd('/')
    }

    return $uri.GetLeftPart([System.UriPartial]::Authority)
}

function Test-SetupDataverseEnvironmentHost {
    <#
    .SYNOPSIS
        Checks whether a host belongs to a supported Dataverse environment domain.
    .DESCRIPTION
        Accepts organization hosts in the public, US Government and China Dataverse
        domains, including regional crmN shards. Rejects discovery hosts, lookalike
        suffixes and arbitrary HTTPS hosts before setup acquires a delegated token.
    .PARAMETER HostName
        Host name from a normalized environment URL.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory)][string]$HostName
    )

    $normalized = $HostName.Trim().TrimEnd('.').ToLowerInvariant()
    if ([string]::IsNullOrWhiteSpace($normalized)) {
        return $false
    }

    return (
        $normalized -match '^(?!globaldisco\.)[a-z0-9](?:[a-z0-9-]*[a-z0-9])?\.crm[0-9]*\.(?:dynamics\.com|microsoftdynamics\.us|appsplatform\.us|dynamics\.cn)$'
    )
}

function Read-SetupDataverseEnvironmentUrl {
    <#
    .SYNOPSIS
        Prompts for a Dataverse environment URL without requiring discovery access.
    .DESCRIPTION
        Accepts only absolute HTTPS Dataverse environment URLs without embedded
        credentials and returns the normalized authority-only form stored in setup
        configuration. Invalid input re-prompts so callers can configure environments
        that discovery does not list or the signed-in user cannot access. Escape
        returns to the previous setup menu or step.
    .PARAMETER Prompt
        Text label for the URL input prompt.
    .PARAMETER PromptGuidanceLines
        Optional prompt-local guidance shown with the URL input.
    .PARAMETER PromptGuidanceDocRelativePath
        Optional documentation path attached to prompt help.
    .PARAMETER PromptGuidanceRef
        Optional ALM4Dataverse reference attached to prompt help.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter()][string]$Prompt = 'Dataverse environment URL (for example: https://contoso.crm.dynamics.com)',
        [Parameter()][string[]]$PromptGuidanceLines,
        [Parameter()][string]$PromptGuidanceDocRelativePath,
        [Parameter()][string]$PromptGuidanceRef
    )

    $validationMessage = ''
    while ($true) {
        $effectiveGuidanceLines = @($PromptGuidanceLines | Where-Object { $null -ne $_ })
        if (-not [string]::IsNullOrWhiteSpace($validationMessage)) {
            $effectiveGuidanceLines = @($validationMessage) + $effectiveGuidanceLines
        }
        $value = Read-TextWithDefault `
            -Prompt $Prompt `
            -PromptGuidanceLines $effectiveGuidanceLines `
            -PromptGuidanceDocRelativePath $PromptGuidanceDocRelativePath `
            -PromptGuidanceRef $PromptGuidanceRef
        $normalizedUrl = ConvertTo-NormalizedEnvironmentUrl -Url $value
        $uri = $null
        if (
            [string]::IsNullOrWhiteSpace($normalizedUrl) -or
            -not [System.Uri]::TryCreate($normalizedUrl, [System.UriKind]::Absolute, [ref]$uri) -or
            $uri.Scheme -ne 'https' -or
            [string]::IsNullOrWhiteSpace($uri.Host) -or
            -not [string]::IsNullOrWhiteSpace($uri.UserInfo) -or
            -not (Test-SetupDataverseEnvironmentHost -HostName $uri.Host)
        ) {
            $validationMessage = 'Enter a full HTTPS Dataverse environment URL without embedded credentials, such as https://contoso.crm.dynamics.com.'
            continue
        }

        return $normalizedUrl
    }
}

function Test-IsValidTenantIdentifier {
    <#
    .SYNOPSIS
        Validates an Entra tenant identifier.

    .DESCRIPTION
        Accepts either a tenant GUID or a tenant domain name
        (for example contoso.onmicrosoft.com).
        This is a local syntax check after trimming, not DNS resolution or tenant
        discovery. The domain pattern is permissive rather than full DNS validation.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$TenantIdentifier
    )

    $value = $TenantIdentifier.Trim()
    if ([string]::IsNullOrWhiteSpace($value)) {
        return $false
    }

    $isGuid = $value -match '^[0-9a-fA-F]{8}-([0-9a-fA-F]{4}-){3}[0-9a-fA-F]{12}$'
    $isDns = $value -match '^[A-Za-z0-9][A-Za-z0-9.-]*\.[A-Za-z]{2,}$'

    return ($isGuid -or $isDns)
}

function Assert-ValidTenantIdentifier {
    <#
    .SYNOPSIS
        Throws when an Entra tenant identifier is invalid.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$TenantIdentifier,
        [Parameter()][string]$Source = 'TenantId'
    )

    if (-not (Test-IsValidTenantIdentifier -TenantIdentifier $TenantIdentifier)) {
        throw "$Source value '$TenantIdentifier' is invalid. Use a tenant GUID or tenant domain (for example, contoso.onmicrosoft.com)."
    }
}

function Test-IsValidUserPrincipalName {
    <#
    .SYNOPSIS
        Checks that a value has the syntax of a UPN (user@domain.tld).
    .DESCRIPTION
        Local syntax check only: it does not query Entra ID or Dataverse, so it cannot
        confirm that the account exists or is licensed.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter()][string]$UserPrincipalName
    )

    if ([string]::IsNullOrWhiteSpace($UserPrincipalName)) {
        return $false
    }

    return ($UserPrincipalName.Trim() -match '^[^@\s]+@[A-Za-z0-9]([A-Za-z0-9-]*[A-Za-z0-9])?(\.[A-Za-z0-9]([A-Za-z0-9-]*[A-Za-z0-9])?)+$')
}

function Read-ServiceAccountUPN {
    # Prompts until a non-empty value is entered and returns it trimmed. Validity is
    # checked separately by Confirm-ServiceAccountUPN so the user can still continue.
    [CmdletBinding()]
    [OutputType([string])]
    param()

    while ($true) {
        $upn = [string](Read-TextWithDefault -Prompt 'Service Account UPN (for example: serviceaccount@contoso.com)')
        if (-not [string]::IsNullOrWhiteSpace($upn)) {
            return $upn.Trim()
        }
        Write-Warning 'Service Account UPN cannot be empty.'
    }
}

function ConvertTo-Alm4DataverseDocumentationRepository {
    # Accepts only GitHub owner/repository text that is safe as two URL path segments.
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter()][string]$Repository
    )

    if ([string]::IsNullOrWhiteSpace($Repository)) {
        return $null
    }

    $trimmed = $Repository.Trim()
    if ($trimmed -notmatch '^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$' -or $trimmed.Contains('..')) {
        return $null
    }

    $parts = $trimmed.Split('/', 2)
    if ($parts[0].Length -gt 100 -or $parts[1].Length -gt 100 -or $parts[0] -eq '.' -or $parts[1] -eq '.') {
        return $null
    }

    return $trimmed
}

function Get-SetupSharedRepositoryConsumerGuidance {
    <#
    .SYNOPSIS
        Explains how consuming repositories adopt a shared-repository update.
    .DESCRIPTION
        Shared-repository updates move only the shared copy. Floating references
        regenerate generated files with APPLY-CONFIG or setup; pinned references need
        an explicit setup version move and apply.
    #>
    [CmdletBinding()]
    [OutputType([string[]])]
    param()

    return [string[]]@(
        'Shared repository updates do not edit any consuming application repository. If the shared workflow template version changed, each consuming repository that follows a floating branch (such as main or stable) must regenerate its generated workflow and pipeline files by running APPLY-CONFIG, or by running setup and applying the changes.'
        'Each consuming repository pinned to a fixed version ref must run setup, move the ref forwards to the new version, and apply the changes.'
    )
}

function Get-SetupSharedRepositoryCreatedGuidance {
    <#
    .SYNOPSIS
        Explains how consuming repositories start using a newly created shared repository.
    .DESCRIPTION
        A shared-repository-only create run never edits an application repository.
        Consuming repositories select the shared copy in setup, which records the
        repository and ref in alm-config.psd1 and regenerates generated files.
    #>
    [CmdletBinding()]
    [OutputType([string[]])]
    param()

    return [string[]]@(
        'No application repository was changed. To use this shared repository, open setup for each application repository and choose Configure an existing repository (or Set up a new application repository for a new one). When setup asks for the shared workflow repository, select this shared repository, choose the branch or version you want to follow, then continue through Preview and Apply. Setup saves the choice in alm-config.psd1 and regenerates the workflow and pipeline files.'
        'Repositories that follow a floating branch (such as main or stable) receive later shared updates automatically and must run APPLY-CONFIG, or run setup and apply, to regenerate their workflow and pipeline files when the template version changes.'
        'Each repository pinned to a fixed version ref must run setup, move the ref forwards to the new version, and apply the changes.'
    )
}

function Get-Alm4DataverseDocumentationRepository {
    # Explicit Repository wins over the setup-resolved source, then the public fallback.
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter()][string]$Repository
    )

    $explicitRepository = ConvertTo-Alm4DataverseDocumentationRepository -Repository $Repository
    if ($explicitRepository) {
        return $explicitRepository
    }

    $resolvedRepository = $null
    try {
        $resolvedRepository = Get-Variable -Name 'Alm4DataverseDocumentationRepository' -Scope Script -ErrorAction SilentlyContinue | Select-Object -ExpandProperty Value
    }
    catch {
        $resolvedRepository = $null
    }

    $normalizedRepository = ConvertTo-Alm4DataverseDocumentationRepository -Repository $resolvedRepository
    if ($normalizedRepository) {
        return $normalizedRepository
    }

    return 'ALM4Dataverse/ALM4Dataverse'
}

function Resolve-Alm4DataverseDocumentationRepositoryFromSource {
    <#
    .SYNOPSIS
        Resolves a GitHub owner/repository from a URL, owner/repository text or local git checkout.
    .DESCRIPTION
        Local checkouts are inspected through remote.origin.url without changing the checkout.
        Unrecognized input and unreadable origins use Fallback, or the public ALM4Dataverse
        repository when Fallback is not a valid owner/repository.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter()][string]$Source,
        [Parameter()][string]$Fallback = 'ALM4Dataverse/ALM4Dataverse'
    )

    $fallbackRepository = ConvertTo-Alm4DataverseDocumentationRepository -Repository $Fallback
    if (-not $fallbackRepository) {
        $fallbackRepository = 'ALM4Dataverse/ALM4Dataverse'
    }

    if (-not [string]::IsNullOrWhiteSpace($Source)) {
        $trimmed = $Source.Trim()
        $candidate = ConvertTo-Alm4DataverseDocumentationRepository -Repository $trimmed
        if ($candidate) {
            return $candidate
        }

        if ($trimmed -match '^(?:https?://github\.com/|git@github\.com:|ssh://git@github\.com/)([^/\s]+)/([^/\s]+?)(?:\.git)?/?$') {
            $candidate = ConvertTo-Alm4DataverseDocumentationRepository -Repository "$($Matches[1])/$($Matches[2])"
            if ($candidate) {
                return $candidate
            }
        }

        if (Test-Path -LiteralPath $trimmed) {
            try {
                $originUrl = (& git -C $trimmed config --get remote.origin.url 2>$null).Trim()
                if (-not [string]::IsNullOrWhiteSpace($originUrl) -and $originUrl -match '^(?:https?://github\.com/|git@github\.com:|ssh://git@github\.com/)([^/\s]+)/([^/\s]+?)(?:\.git)?/?$') {
                    $candidate = ConvertTo-Alm4DataverseDocumentationRepository -Repository "$($Matches[1])/$($Matches[2])"
                    if ($candidate) {
                        return $candidate
                    }
                }
            }
            catch {
                Write-Verbose 'Could not resolve the local repository origin; using the fallback repository.'
            }
        }
    }

    return $fallbackRepository
}

function Get-Alm4DataverseDocumentationRef {
    # Explicit Ref wins over the setup-resolved source and script ALM4DataverseRef;
    # blank/missing state uses stable. URL construction encodes each ref segment.
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter()][string]$Ref
    )

    if (-not [string]::IsNullOrWhiteSpace($Ref)) {
        return $Ref
    }

    $resolvedRef = $null
    try {
        $resolvedRef = Get-Variable -Name 'Alm4DataverseDocumentationRef' -Scope Script -ErrorAction SilentlyContinue | Select-Object -ExpandProperty Value
    }
    catch {
        $resolvedRef = $null
    }

    if ([string]::IsNullOrWhiteSpace($resolvedRef)) {
        try {
            $resolvedRef = Get-Variable -Name 'ALM4DataverseRef' -Scope Script -ErrorAction SilentlyContinue | Select-Object -ExpandProperty Value
        }
        catch {
            $resolvedRef = $null
        }
    }

    if ([string]::IsNullOrWhiteSpace($resolvedRef)) {
        return 'stable'
    }

    return $resolvedRef
}

function Set-Alm4DataverseDocumentationSource {
    <#
    .SYNOPSIS
        Records the shared repository and ref used by setup documentation links.
    .DESCRIPTION
        Only bound parameters update the source so callers can change the repository or ref
        independently. Invalid repository text is discarded so URL construction falls back
        to the public ALM4Dataverse repository. When a browser setup host exists, its identity
        and published state are refreshed together with the documentation source.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Updates only in-memory setup documentation link state.')]
    [CmdletBinding()]
    param(
        [Parameter()][AllowEmptyString()][string]$Repository,
        [Parameter()][AllowEmptyString()][string]$Ref
    )

    if ($PSBoundParameters.ContainsKey('Repository')) {
        $normalizedRepository = ConvertTo-Alm4DataverseDocumentationRepository -Repository $Repository
        if ($normalizedRepository) {
            $script:Alm4DataverseDocumentationRepository = $normalizedRepository
        }
        else {
            Remove-Variable -Name 'Alm4DataverseDocumentationRepository' -Scope Script -ErrorAction SilentlyContinue
        }
    }

    if ($PSBoundParameters.ContainsKey('Ref')) {
        if ([string]::IsNullOrWhiteSpace($Ref)) {
            Remove-Variable -Name 'Alm4DataverseDocumentationRef' -Scope Script -ErrorAction SilentlyContinue
        }
        else {
            $script:Alm4DataverseDocumentationRef = $Ref
        }
    }

    $webHost = Get-Variable -Name 'SetupWebHost' -Scope Script -ValueOnly -ErrorAction SilentlyContinue
    if ($null -ne $webHost) {
        if ($webHost.PSObject.Properties.Name -contains 'DocumentationRepository') {
            $webHost.DocumentationRepository = Get-Alm4DataverseDocumentationRepository
        }
        if ($PSBoundParameters.ContainsKey('Ref')) {
            $webHost.Reference = Get-Alm4DataverseDocumentationRef
        }
        if (Get-Command -Name 'Publish-SetupWebState' -CommandType Function -ErrorAction SilentlyContinue) {
            Publish-SetupWebState -Force
        }
    }
}

function Get-Alm4DataverseDocUrl {
    # Official ALM4Dataverse links open the versioned documentation site for the
    # running release or branch: release tags use /vX.Y.Z/, stable uses /stable/,
    # and development refs use /latest/. Fork repositories keep repository tree
    # links with each repository, ref and path segment URL-encoded.
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][string]$RelativePath,
        [Parameter()][string]$Ref,
        [Parameter()][string]$Repository
    )

    $effectiveRef = (Get-Alm4DataverseDocumentationRef -Ref $Ref).Trim()
    $documentationRepository = Get-Alm4DataverseDocumentationRepository -Repository $Repository
    $normalizedPath = $RelativePath.TrimStart('/').Replace('\', '/')
    if ($documentationRepository -ieq 'ALM4Dataverse/ALM4Dataverse') {
        $versionSegment = switch -Regex ($effectiveRef) {
            '^v\d+\.\d+\.\d+(?:\.\d+)?$' { $effectiveRef; break }
            '^\d+\.\d+\.\d+(?:\.\d+)?$' { "v$effectiveRef"; break }
            '^stable$' { 'stable'; break }
            default { 'latest' }
        }

        $normalizedPath = $normalizedPath.Trim()
        $fragment = ''
        $hashIndex = $normalizedPath.IndexOf('#')
        if ($hashIndex -ge 0) {
            $fragment = $normalizedPath.Substring($hashIndex)
            $normalizedPath = $normalizedPath.Substring(0, $hashIndex)
        }
        $normalizedPath = $normalizedPath.Trim('/')
        if ($normalizedPath -eq 'docs') {
            $normalizedPath = ''
        }
        elseif ($normalizedPath.StartsWith('docs/')) {
            $normalizedPath = $normalizedPath.Substring(5)
        }
        $normalizedPath = ($normalizedPath -replace '\.md$', '').Trim('/')
        if ($normalizedPath -in @('index', 'README')) {
            $normalizedPath = ''
        }
        $encodedSitePath = (@($normalizedPath.Split('/')) | Where-Object { $_ } | ForEach-Object { [uri]::EscapeDataString($_) }) -join '/'
        $baseUrl = "https://alm4dataverse.github.io/$versionSegment"
        if ($encodedSitePath) {
            return "$baseUrl/$encodedSitePath/$fragment"
        }
        return "$baseUrl/$fragment"
    }

    $repositoryParts = $documentationRepository.Split('/', 2)
    $encodedRepository = (@($repositoryParts[0], $repositoryParts[1]) | ForEach-Object { [uri]::EscapeDataString($_) }) -join '/'
    $encodedRef = (@($effectiveRef.Split('/')) | ForEach-Object { [uri]::EscapeDataString($_) }) -join '/'
    $encodedPath = (@($normalizedPath.Split('/')) | ForEach-Object { [uri]::EscapeDataString($_) }) -join '/'
    return "https://github.com/$encodedRepository/tree/$encodedRef/$encodedPath"
}

function Get-SetupGuidanceHeaderMarkup {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Header
    )

    Initialize-SpectreConsole

    $leftMarkup = "[bold]$(ConvertTo-SpectreMarkupLiteral -Text $Header)[/]"
    return $leftMarkup
}

function Write-SetupPanelBottomBorderOverlay {
    <#
    .SYNOPSIS
        Best-effort placement of a markup label over the last rendered panel border.
    .PARAMETER VisibleText
        Plain-text counterpart of MarkupText, used for horizontal placement.
    .PARAMETER PanelWriteStartTop
        Cursor row captured before the panel write, used to infer its bottom border.
    .DESCRIPTION
        Assumes character count approximates display width. Unsupported cursor APIs
        or rendering errors are verbose-only; cursor restoration occurs on success.
    #>
    [CmdletBinding()]
    param(
        [Parameter()][string]$VisibleText,
        [Parameter()][string]$MarkupText,
        [Parameter(Mandatory)][int]$PanelWriteStartTop
    )

    if ([string]::IsNullOrWhiteSpace($VisibleText) -or [string]::IsNullOrWhiteSpace($MarkupText)) {
        return
    }

    try {
        $savedLeft = [Console]::CursorLeft
        $savedTop = [Console]::CursorTop
        $windowWidth = [Console]::WindowWidth

        if ($windowWidth -le 0) {
            return
        }

        $overlayRow = if ($savedLeft -eq 0 -and $savedTop -gt $PanelWriteStartTop) {
            $savedTop - 1
        }
        else {
            $savedTop
        }

        $overlayColumn = [Math]::Max($windowWidth - $VisibleText.Length - 2, 1)
        [Console]::SetCursorPosition($overlayColumn, $overlayRow)
        [Spectre.Console.AnsiConsole]::Write([Spectre.Console.Markup]::new($MarkupText))
        [Console]::SetCursorPosition($savedLeft, $savedTop)
    }
    catch {
        Write-Verbose 'The console host could not display the guidance overlay; continuing without the overlay.'
    }
}

function Write-SetupGuidance {
    <#
    .SYNOPSIS
        Displays escaped guidance with an F1 help hint when a documentation page is available.
    .DESCRIPTION
        Blank lines are omitted; a documentation page alone can produce a panel.
        Updates the script prompt-document context even when there is nothing to
        render, unless SkipContextUpdate is set. A rendered panel requires a nonblank
        trimmed header. The F1 hint placement is best-effort; other console failures
        propagate.
    .PARAMETER Ref
        Documentation revision, falling back to script ALM4DataverseRef then stable.
    #>
    [CmdletBinding()]
    param(
        [Parameter()][string[]]$Lines,
        [Parameter()][string]$DocRelativePath,
        [Parameter()][string]$Ref,
        [Parameter(Mandatory)][ValidateNotNullOrEmpty()][string]$Header,
        [Parameter()][switch]$SkipContextUpdate,
        [Parameter()][switch]$OmitTrailingSpacer
    )

    Initialize-SpectreConsole

    if (-not $SkipContextUpdate) {
        Set-SetupPromptDocContext -DocRelativePath $DocRelativePath -Ref $Ref
    }

    $contentLines = @()
    foreach ($line in @($Lines)) {
        if (-not [string]::IsNullOrWhiteSpace($line)) {
            $contentLines += "- $(ConvertTo-SpectreMarkupLiteral -Text $line)"
        }
    }

    $docUrl = Get-SetupPromptHelpUrl -DocRelativePath $DocRelativePath -Ref $Ref
    if ([string]::IsNullOrWhiteSpace($docUrl)) {
        Remove-Variable -Name 'SetupActivePromptHelpUrl' -Scope Script -ErrorAction SilentlyContinue
    }
    else {
        $script:SetupActivePromptHelpUrl = $docUrl
    }

    if ($contentLines.Count -eq 0 -and [string]::IsNullOrWhiteSpace($docUrl)) {
        return
    }

    $effectiveHeader = $Header.Trim()

    if ([string]::IsNullOrWhiteSpace($effectiveHeader)) {
        throw 'Write-SetupGuidance requires a specific non-empty header.'
    }

    $panelContentText = if ($contentLines.Count -gt 0) { $contentLines -join [Environment]::NewLine } else { '[grey][/]' }
    $panelHeaderMarkup = Get-SetupGuidanceHeaderMarkup -Header $effectiveHeader
    $panelWriteStartTop = 0
    try {
        $panelWriteStartTop = [Console]::CursorTop
    }
    catch {
        $panelWriteStartTop = 0
    }

    [Spectre.Console.AnsiConsole]::Write((New-SpectrePanel -Content ([Spectre.Console.Markup]::new($panelContentText)) -HeaderMarkup $panelHeaderMarkup -BorderColor 'springgreen3' -Expand))
    $script:SetupGuidancePanelVisible = $true

    if (-not [string]::IsNullOrWhiteSpace($docUrl)) {
        $overlayVisibleText = ' F1 for help '
        $overlayMarkup = "[grey]$(ConvertTo-SpectreMarkupLiteral -Text $overlayVisibleText)[/]"
        Write-SetupPanelBottomBorderOverlay -VisibleText $overlayVisibleText -MarkupText $overlayMarkup -PanelWriteStartTop $panelWriteStartTop
    }

    if (-not $OmitTrailingSpacer) {
        [Spectre.Console.AnsiConsole]::WriteLine()
    }
}

function Read-TextWithDefault {
    <#
    .SYNOPSIS
        Reads trimmed text, with optional default or explicitly empty input.
    .DESCRIPTION
        Blank input returns a nonblank DefaultValue unchanged before considering
        AllowEmpty; otherwise AllowEmpty returns an empty string and required input
        retries. Nonblank typed values are trimmed. Prompt errors propagate after
        status-bar cleanup. A blank prompt label is rejected. Escape returns to the
        previous setup menu or step, or cancels when there is no parent.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][string]$Prompt,
        [Parameter()][string]$DefaultValue,
        [Parameter()][string[]]$PromptGuidanceLines,
        [Parameter()][string]$PromptGuidanceDocRelativePath,
        [Parameter()][string]$PromptGuidanceRef,
        [Parameter()][switch]$AllowEmpty
    )

    Initialize-SpectreConsole

    while ($true) {
        if ([string]::IsNullOrWhiteSpace($Prompt)) {
            throw 'Read-TextWithDefault received an empty prompt label. This would create an ambiguous input prompt.'
        }

        $value = $null
        Write-SetupPromptFrame `
            -PromptText $Prompt `
            -PromptKind 'Text' `
            -PromptGuidanceLines $PromptGuidanceLines `
            -PromptGuidanceDocRelativePath $PromptGuidanceDocRelativePath `
            -PromptGuidanceRef $PromptGuidanceRef
        if (-not [string]::IsNullOrWhiteSpace($DefaultValue)) {
            Show-SetupStatusBarAtBottom -PromptKind 'Text'
            try {
                $promptText = Get-SetupPromptInlineText -PromptKind 'Text' -PromptText $Prompt
                $defaultValue = $DefaultValue
                $value = Invoke-SetupPromptWithEscapeNavigation -ArgumentList @($promptText, $defaultValue) -ScriptBlock {
                    param($textPrompt, $textDefaultValue)
                    Invoke-GenericStaticMethod `
                        -Type ([Spectre.Console.AnsiConsole]) `
                        -MethodName 'Ask' `
                        -GenericTypeArguments ([Type[]]@([string])) `
                        -Arguments @($textPrompt, $textDefaultValue)
                }
            }
            finally {
                Clear-SetupStatusBarAtBottom
            }
        }
        else {
            Show-SetupStatusBarAtBottom -PromptKind 'Text'
            $textPrompt = [Spectre.Console.TextPrompt[string]]::new((Get-SetupPromptInlineText -PromptKind 'Text' -PromptText $Prompt))
            if ($AllowEmpty) {
                $textPrompt.AllowEmpty = $true
            }

            try {
                $value = Invoke-SetupPromptWithEscapeNavigation -ArgumentList @($textPrompt) -ScriptBlock {
                    param($promptObject)
                    $promptObject.Show([Spectre.Console.AnsiConsole]::Console)
                }
            }
            finally {
                Clear-SetupStatusBarAtBottom
            }
        }

        if ([string]::IsNullOrWhiteSpace($value)) {
            if (-not [string]::IsNullOrWhiteSpace($DefaultValue)) {
                return $DefaultValue
            }
            if ($AllowEmpty) {
                return ''
            }

            [Spectre.Console.AnsiConsole]::MarkupLine('[red]A value is required. Please try again.[/]')
            continue
        }

        return $value.Trim()
    }
}
